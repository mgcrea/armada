"""Armada build overflow. The app installs this file and buildslot on a trusted Mac."""
import base64
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import select
import shutil
import signal
import stat
import subprocess as sp
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
LIMIT = 64 * 1024 * 1024


WORKER = ".local/lib/armada/worker-v2"


def ssh_command(host, command):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]*", host):
        raise ValueError("Enter a host name or SSH alias from ~/.ssh/config.")
    return ["/usr/bin/ssh", "-Ta", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
            "-oConnectTimeout=5", "-oServerAliveInterval=5", "-oServerAliveCountMax=2",
            host, command]


def connect(host):
    # Only a fixed bootstrap goes through the remote shell. Transfer both files on stdin.
    import shlex
    bootstrap = """
import base64, json, os, pathlib, subprocess, sys, tempfile
os.umask(0o077)
toolchain, xcode, script, binary = json.load(sys.stdin)
def check(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True, timeout=12).strip()
if check('/usr/bin/swift', '--version') != toolchain:
    sys.exit('Swift toolchains differ. Select matching Xcode versions on both Macs.')
if check('/usr/bin/xcodebuild', '-version') != xcode:
    sys.exit('Xcode versions differ. Select matching Xcode versions on both Macs.')
print(xcode)
root = pathlib.Path.home() / '.local/lib/armada/worker-v2'
root.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=root) as tmp:
    for name, encoded in [('buildslot', binary), ('overflow.py', script)]:
        path = pathlib.Path(tmp) / name
        path.write_bytes(base64.b64decode(encoded, validate=True))
        if name == 'buildslot':
            path.chmod(0o700)
            check(str(path), 'status')
        os.replace(path, root / name)
"""
    command = ssh_command(host, "/usr/bin/python3 -I -c " + shlex.quote(bootstrap))
    helper = HERE.parent / "Helpers/buildslot"
    payload = [version(), xcode_version(), *(base64.b64encode(p.read_bytes()).decode()
                            for p in (Path(__file__), helper))]
    result = sp.run(command, input=json.dumps(payload), text=True, timeout=35)
    return result.returncode


def xcode_request(args, verify):
    if not args or args[0] not in ("test", "build") or (args[0] == "build" and not verify):
        raise ValueError("expected test or explicit verification build")
    result, seen = [args[0]], set()
    tokens = iter(args[1:])
    for flag in tokens:
        if flag in seen:
            raise ValueError("duplicate flag")
        seen.add(flag)
        if flag == "CODE_SIGNING_ALLOWED=NO" or (
                args[0] == "test" and re.fullmatch(r"-only-testing:[\w./-]+", flag)):
            result.append(flag)
            continue
        value = next(tokens, "")
        if flag == "-derivedDataPath" and value and not value.startswith("-"):
            continue
        if not ((flag == "-project" and re.fullmatch(r"[\w][\w .-]*\.xcodeproj", value))
                or (flag == "-scheme" and re.fullmatch(r"[\w][\w .-]*", value))
                or (flag == "-configuration" and value == "Debug")
                or (flag == "-destination" and (value == "platform=macOS" or
                    (args[0] == "build" and value == "generic/platform=iOS Simulator")))):
            raise ValueError("unsupported Xcode option")
        result.extend((flag, value))
    if not {"-project", "-scheme"} <= seen or (
            args[0] == "build" and "CODE_SIGNING_ALLOWED=NO" not in seen):
        raise ValueError("expected a project and scheme, and unsigned build checks")
    return result


SECRETS = (".key", ".pem", ".p12", ".env", ".mobileprovision", ".p8", ".cer", ".pfx",
           ".provisionprofile")


def xcode_input(name):
    parts = name.split("/")
    return (all(part and not part.startswith(".") and part != "xcuserdata" for part in parts)
            and not name.lower().endswith(SECRETS))


def xcode_version():
    return sp.check_output(["/usr/bin/xcodebuild", "-version"], text=True, timeout=12).strip()


def request(args):
    if not args or args[0] != "test":
        raise ValueError("expected test")
    package, filters = Path.cwd(), []
    seen = set()
    for i in range(1, len(args), 2):
        flag = args[i]
        if i + 1 == len(args) or flag in seen or args[i+1].startswith("-"):
            raise ValueError("unsupported flags")
        seen.add(flag)
        if flag == "--package-path":
            package = Path(args[i+1])
        elif flag == "--filter":
            filters = [flag, args[i+1]]
        else:
            raise ValueError("unsupported flags")
    return package.resolve(strict=True), filters


def allowed(name):
    parts = name.split("/")
    return (name in ("Package.swift", "Package.resolved") or
            (parts[0] in ("Sources", "Tests") and len(parts) > 1
             and all(p and not p.startswith(".") for p in parts)
             and not name.lower().endswith(SECRETS)))


def checkout(folder):
    """The Git directory that `folder`'s worktrees share, and where `folder` sits in its own.

    Read from the links Git keeps, not asked of Git, which takes a .git file at its word and can
    rewrite the link back to match. A worktree counts only when its repository points back at it,
    so a copied or forged .git cannot borrow another repository's approval.
    """
    top = next((p for p in (folder, *folder.parents) if os.path.lexists(p / ".git")), None)
    if top is None:
        raise ValueError("not in a Git repository")
    git = top / ".git"
    if git.is_dir():
        common = git
    else:
        link = git.read_text()
        if not link.startswith("gitdir: "):
            raise ValueError("unknown Git link")
        # Either path may be relative to the file's own folder. An absolute one replaces it.
        entry = (top / link[len("gitdir: "):].rstrip("\n")).resolve(strict=True)
        common = entry.parent.parent
        if (entry.parent.name != "worktrees"
                or (entry / (entry / "gitdir").read_text().rstrip("\n")).resolve() != git):
            raise ValueError("not a worktree of its repository")
    return common, folder.relative_to(top)


def approved(root, folders, repositories=()):
    """Whether `root` may be sent: an approved folder, or any folder of an approved repository.

    Either counts in every worktree of the repository it was approved in. A repository is sent
    without its hidden folders, so its approval does not reach a package inside one.
    """
    if str(root) in folders:
        return True
    try:
        common, inside = checkout(root)
    except (OSError, RuntimeError, ValueError):
        return False
    if any(part.startswith(".") for part in inside.parts):
        repositories = ()
    for path, wanted in [*((p, inside) for p in folders), *((p, Path(".")) for p in repositories)]:
        try:
            # Approvals are stored resolved. One that is gone would be looked up in whatever
            # repository is above it, and one that is now a link leads to another folder.
            if (Path(path).resolve(strict=True) == Path(path)
                    and checkout(Path(path)) == (common, wanted)):
                return True
        except (OSError, RuntimeError, ValueError):
            continue
    return False


def open_input(path):
    # Pin each parent while opening the next one so a concurrent symlink swap
    # cannot redirect an approved path outside the selected checkout.
    directory = os.open("/", os.O_RDONLY | os.O_DIRECTORY)
    try:
        for part in path.parts[1:-1]:
            child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
            os.close(directory)
            directory = child
        fd = os.open(path.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
        return os.fdopen(fd, "rb")
    finally:
        os.close(directory)


SOURCES = (".swift", ".h", ".hh", ".hpp", ".c", ".cc", ".cpp", ".cxx", ".m", ".mm", ".metal",
           ".inc", ".pch", ".modulemap")
SETTINGS = (".pbxproj", ".xcscheme", ".xctestplan", ".xcconfig", ".xcfilelist",
            ".sh", ".bash", ".zsh", ".py", ".rb", ".pl")


def named(path):
    """The text of a file that can name what an Xcode build or its tests read, or nothing."""
    try:
        if path.is_symlink() or not path.is_file():
            return ""
        if path.suffix not in SOURCES + SETTINGS:
            with path.open("rb") as f:
                if f.read(2) != b"#!":
                    return ""
        text = path.read_text(errors="replace")
    except OSError:
        return ""
    if path.suffix in SOURCES:
        # Includes, a manifest's dependencies and a test's fixtures are strings. Comments name more.
        text = "\n".join(re.findall(r'"""[\s\S]*?"""|#"[^\n]*?"#|"[^"\n]*"', text))
    # A project file holds a script on one line, where \n would read as a letter before a name.
    return re.sub(r"\\[nrt]", " ", text)


def needed(root, names, project):
    """`names` without the folders beside `project` that nothing in the build names, and those.

    Folders are weighed whole, where they leave the path down to the project: apps/website and
    docs for apps/apple/App.xcodeproj, and apps/apple/Screenshots. One is kept when the project
    names it, or a file in a folder already kept does. Loose files always are.
    """
    base = Path(project).parent.parts
    folders, queue = {}, []
    for name in names:
        parts = name.split("/")
        depth = 0
        while depth < len(base) and depth < len(parts) - 1 and parts[depth] == base[depth]:
            depth += 1
        if depth == len(parts) - 1:
            queue.append(name)
        else:
            folders.setdefault("/".join(parts[:depth+1]), []).append(name)
    kept = list(queue)
    queue += folders.get(project, [])
    kept += folders.pop(project, [])
    while queue:
        text = "\n".join(named(root / name) for name in queue)
        queue = []
        for folder in list(folders):
            last = folder.rsplit("/", 1)[-1]
            # Anything else may be escaped in a project or a script, so such a folder is kept.
            plain = re.fullmatch(r"[\w.+-]+", last, re.ASCII)
            # After a dot it is an identifier, as in com.example.App.screenshots, not a path.
            start = r"(?:(?<![\w.-])|(?<=-[ILF])|(?<=-isystem))"
            if not plain or re.search(rf"{start}{re.escape(last)}(?![\w-])", text, re.I):
                queue += folders.pop(folder)
        kept += queue
    return kept, sorted(folders)


def size(path):
    try:
        return path.lstat().st_size
    except OSError:
        return 0


def snapshot(root, xcode=False, project=None):
    """The files to send, and the folders left out to fit them under the limit."""
    if any(os.getenv(k) for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")):
        raise ValueError("custom Git checkout")
    names = sp.check_output(["/usr/bin/git", "ls-files", "-z", "--cached", "--others",
                             "--exclude-standard", "--", "."], cwd=root)
    names = [raw.decode() for raw in names.split(b"\0") if raw]
    left_out = []
    if xcode:
        names = [name for name in names if not (
            name.startswith(".") or "/." in name or "xcuserdata" in name.split("/"))]
        if project and sum(size(root / name) for name in names) > LIMIT:
            names, left_out = needed(root, names, project)
    files, total = {}, 0
    for name in names:
        path = root / name
        if not path.is_relative_to(root) or ".." in path.parts or path.resolve() != path or path.is_symlink():
            raise ValueError("linked inputs")
        if not path.exists():
            continue
        if not (xcode_input(name) if xcode else allowed(name)) or not path.is_file():
            raise ValueError("unsupported package layout")
        with open_input(path) as f:
            info = os.fstat(f.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_size > LIMIT - total:
                raise ValueError("unsupported input or snapshot over 64 MiB")
            data = f.read(info.st_size + 1)
            if len(data) != info.st_size or os.fstat(f.fileno()).st_mtime_ns != info.st_mtime_ns:
                raise ValueError("input changed during snapshot")
            total += len(data)
            files[name] = (data, info.st_mode & 0o111)
    if not xcode and "Package.swift" not in files:
        raise ValueError("missing manifest")
    return files, left_out


def version():
    return sp.check_output(["/usr/bin/swift", "--version"], text=True, stderr=sp.STDOUT, timeout=10).strip()


def send(stream, value):
    stream.write(json.dumps(value).encode() + b"\n")
    stream.flush()


def receive(stream):
    return json.loads(stream.readline())


def digest(data):
    return hashlib.sha256(data).hexdigest()


def client(binary, config, tool, args):
    def timeout(*_):
        ssh.kill()
        raise TimeoutError("worker preflight timed out")

    committed = False
    try:
        settings = json.loads(Path(config).read_text())
        if settings["enabled"] is not True:
            raise ValueError("disabled")
        host = settings["host"]
        xcode = tool == "xcodebuild"
        if xcode:
            filters = xcode_request(args, os.getenv("ARMADA_BUILD_MODE") == "verify")
            root = Path.cwd().resolve()
            while not (root / ".git").exists():
                if root.parent == root:
                    raise ValueError("expected a Git root")
                root = root.parent
            if not approved(root, settings["projects"]):
                raise ValueError("unapproved repository")
            relative = str(Path.cwd().resolve().relative_to(root))
            project = str(Path(relative) / filters[filters.index("-project")+1])
        else:
            root, filters = request(args)
            if not approved(root, settings["packages"], settings["projects"]):
                raise ValueError("unapproved package")
            relative, project = ".", None
        if os.environ.get("TOOLCHAINS") or os.environ.get("DEVELOPER_DIR"):
            raise ValueError("custom toolchain")
        files, left_out = snapshot(root, xcode, project)
        if xcode and project + "/project.pbxproj" not in files:
            raise ValueError("missing Xcode project")
        manifest = {n: [digest(b), mode] for n, (b, mode) in files.items()}
        key = digest((os.uname().nodename + ":" + str(root)).encode())
        hello = [2, key, version(), tool, relative, filters, manifest,
                 xcode_version() if xcode else None]
        command = ssh_command(host, f"/usr/bin/python3 -I ~/{WORKER}/overflow.py --worker")
        with sp.Popen(command, stdin=sp.PIPE, stdout=sp.PIPE) as ssh:
            signal.signal(signal.SIGALRM, timeout)
            signal.alarm(30)
            send(ssh.stdin, hello)
            missing = receive(ssh.stdout)
            if not isinstance(missing, list) or len(missing) > len(files):
                raise ValueError("invalid worker response")
            for name in missing:
                send(ssh.stdin, base64.b64encode(files[name][0]).decode())
            remote = receive(ssh.stdout)
            if not isinstance(remote, str) or not remote.startswith("/"):
                raise ValueError("worker unavailable")
            print(f"[armada] {host} · synced {len(missing)} files", file=sys.stderr)
            if left_out:
                print(f"[armada] not sent, to stay under {LIMIT >> 20} MiB: {', '.join(left_out)}",
                      file=sys.stderr)
            # Once the start byte may have reached SSH, never replay the test locally.
            signal.alarm(0)
            committed = True
            send(ssh.stdin, "start")
            for line in ssh.stdout:
                sys.stdout.buffer.write(line.replace(remote.encode(), os.fsencode(root)))
                sys.stdout.buffer.flush()
            code = ssh.wait()
            if code and left_out:
                print("[armada] If this failed for want of a folder that was not sent, run it "
                      "again with ARMADA_BUILD_MODE=local.", file=sys.stderr)
            return code
    # RuntimeError is what Path.resolve() raises on a link that loops.
    except (OSError, RuntimeError, ValueError, KeyError, TypeError, sp.SubprocessError) as error:
        signal.alarm(0)
        if committed:
            print(f"[armada] remote transport failed: {error}", file=sys.stderr)
            return 255
        print(f"[armada] using local queue ({error})", file=sys.stderr)
        os.environ["ARMADA_BUILD_MODE"] = "local"
        os.execv(binary, [binary, "--as", tool, *args])


def execute(command, cwd):
    # SSH closes stdin when the caller disappears. Keep it separate from test input.
    child = sp.Popen(command, cwd=cwd, stdin=sp.DEVNULL, start_new_session=True,
                     env=dict(os.environ, ARMADA_BUILD_MODE="local"))
    try:
        while child.poll() is None:
            if select.select([sys.stdin], [], [], 0.2)[0]:
                return 130
        return child.returncode
    finally:
        if child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except ProcessLookupError:
                child.wait()
                return 130
            time.sleep(1)
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                # Darwin can report EPERM for a group containing only a zombie.
                if child.poll() is None:
                    raise
            child.wait()


def worker():
    os.umask(0o077)
    protocol, key, toolchain, tool, relative, filters, manifest, xcode_build = receive(sys.stdin.buffer)
    helper = HERE / "buildslot"
    xcode = tool == "xcodebuild"
    if (protocol != 2 or not re.fullmatch("[0-9a-f]{64}", key)
            or not os.access(helper, os.X_OK) or toolchain != version()
            or Path(relative).is_absolute() or ".." in Path(relative).parts):
        return 75
    if xcode:
        if xcode_build != xcode_version() or xcode_request(filters, True) != filters:
            return 75
    elif (tool != "swift" or relative != "." or request(["test", *filters])[1] != filters
          or "Package.swift" not in manifest):
        return 75
    cache = HERE / "workspaces" / key
    cache.mkdir(parents=True, exist_ok=True)
    with (cache / "lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 75
        source = cache / "package"
        # Rebuild the input tree from regular files only. Keep SwiftPM's scratch path stable.
        with tempfile.TemporaryDirectory(dir=cache) as tmp:
            missing = []
            for name, (expected, mode) in manifest.items():
                if not (xcode_input(name) if xcode else allowed(name)):
                    return 75
                old = source / name
                dest = Path(tmp) / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                if old.is_file() and old.resolve() == old and digest(old.read_bytes()) == expected:
                    os.link(old, dest)
                else:
                    missing.append(name)
            send(sys.stdout.buffer, missing)
            for name in missing:
                data = base64.b64decode(receive(sys.stdin.buffer), validate=True)
                if digest(data) != manifest[name][0]:
                    return 75
                (Path(tmp) / name).write_bytes(data)
            for name, (_, mode) in manifest.items():
                (Path(tmp) / name).chmod(0o600 | (mode & 0o111))
            if source.exists():
                shutil.rmtree(source)
            os.rename(tmp, source)
        cwd = source / relative
        if not cwd.is_dir():
            return 75
        send(sys.stdout.buffer, str(source))
        if receive(sys.stdin.buffer) != "start":
            return 75
        if xcode:
            args = [*filters, "-derivedDataPath", cache / "DerivedData"]
        else:
            args = ["test", "--scratch-path", cache / "scratch", *filters]
        return execute([helper, "--as", tool, *args], cwd)


if __name__ == "__main__":
    if sys.argv[1:] == ["--worker"]:
        for sig in (signal.SIGHUP, signal.SIGTERM):
            signal.signal(sig, lambda *_: sys.exit(130))
        sys.exit(worker())
    if sys.argv[1:2] == ["--connect"]:
        try:
            sys.exit(connect(sys.argv[2]))
        except (ValueError, OSError, sp.SubprocessError) as error:
            sys.exit(f"Worker setup failed: {error}")
    sys.exit(client(*sys.argv[1:4], sys.argv[4:]))
