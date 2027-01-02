import contextlib
import io
import os
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import unittest
from unittest.mock import patch

import overflow as o


class OverflowTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = self.home = Path(tmp.name).resolve()
        self.package = home / "my package"
        self.package.mkdir()
        sp.check_call(["git", "init", "-q"], cwd=self.package)
        (self.package / "Package.swift").write_text("manifest")
        (self.package / "Sources").mkdir()
        self.input = self.package / "Sources/test.swift"
        self.input.write_text("first")
        self.config = home / ".local/lib/armada"
        self.config.mkdir(parents=True)
        self.script = self.config / "overflow.py"
        self.script.write_bytes(Path(o.__file__).read_bytes())
        self.settings = self.config / "remote.json"
        self.settings.write_text(o.json.dumps(dict(enabled=True, host="mini",
                                                   packages=[str(self.package)], projects=[])))
        self.swift = self.config / "buildslot"
        self.swift.write_text('#!/bin/sh\ncat Sources/test.swift > "$HOME/output"\necho "$@"\nexit 7\n')
        self.swift.chmod(0o700)

    def test_scope(self):
        for args in (["build"], ["test", "--skip-build"], ["test", "--scratch-path", "/tmp"]):
            with self.assertRaises(ValueError):
                o.request(args)
        self.input.unlink()
        self.input.symlink_to("/etc/hosts")
        with self.assertRaises(ValueError):
            o.snapshot(self.package)

    def test_local_fallback(self):
        with patch.object(o, "HERE", self.config), patch.dict(os.environ), \
                patch.object(os, "execv", side_effect=SystemExit) as run:
            with self.assertRaises(SystemExit):
                o.client("shim", self.settings, "swift", ["test", "--skip-build"])
            run.assert_called_once_with("shim", ["shim", "--as", "swift", "test", "--skip-build"])
            self.assertEqual(os.environ["ARMADA_BUILD_MODE"], "local")

    def test_link_loop_falls_back(self):
        (self.package / "Sources/loop").symlink_to("loop")
        with patch.dict(os.environ), patch.object(os, "execv", side_effect=SystemExit) as run:
            with self.assertRaises(SystemExit):
                o.client("shim", self.settings, "swift",
                         ["test", "--package-path", str(self.package)])
            run.assert_called_once()

    def test_invalid_host(self):
        for host in ("-oProxyCommand=foo", "a;echo", "mini/foo", "", "user@host"):
            with self.assertRaises(ValueError):
                o.ssh_command(host, "command")

    def test_xcode_snapshot(self):
        (self.package / ".env").write_text("private")
        (self.package / ".gitignore").write_text("ignored.txt")
        (self.package / "ignored.txt").write_text("private")
        files, left_out = o.snapshot(self.package, True)
        self.assertEqual(left_out, [])
        self.assertEqual(set(files), {"Package.swift", "Sources/test.swift"})
        (self.package / "signing.p12").write_text("private")
        with self.assertRaises(ValueError):
            o.snapshot(self.package, True)

    def enter(self, folder):
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(folder)

    def approve(self, **lists):
        settings = dict(enabled=True, host="mini", packages=[], projects=[])
        self.settings.write_text(o.json.dumps({**settings, **lists}))

    def run_client(self, tool, args):
        """What `client` printed, with only the SSH transport replaced: both peers are real."""
        popen = sp.Popen
        def transport(cmd, **kwargs):
            if cmd[0] == "/usr/bin/ssh":
                self.assertEqual(cmd[-2], "mini")
                cmd = [sys.executable, "-I", self.script, "--worker"]
                kwargs["env"] = dict(os.environ, HOME=str(self.home))
            return popen(cmd, **kwargs)
        printed = io.StringIO()
        with patch.object(o, "HERE", self.config), patch.object(sp, "Popen", transport), \
                patch.object(os, "execv", side_effect=AssertionError("unexpected replay")), \
                contextlib.redirect_stderr(printed):
            self.assertEqual(o.client("shim", self.settings, tool, args), 7)
        return printed.getvalue()

    def test_unapproved_project(self):
        # Everything else about it qualifies, so only the approval can stop it.
        self.enter(self.app() / "apps/apple")
        args = ["test", "-project", "App.xcodeproj", "-scheme", "App"]
        printed = io.StringIO()
        with patch.dict(os.environ), patch.object(os, "execv", side_effect=SystemExit) as run, \
                patch.object(o, "send", side_effect=AssertionError("unexpected transfer")), \
                contextlib.redirect_stderr(printed):
            with self.assertRaises(SystemExit):
                o.client("shim", self.settings, "xcodebuild", args)
            run.assert_called_once_with("shim", ["shim", "--as", "xcodebuild", *args])
        self.assertIn("unapproved repository", printed.getvalue())

    def test_xcode_loopback(self):
        root = self.app()
        self.approve(projects=[str(root)])
        self.enter(root / "apps/apple")
        self.swift.write_text('#!/bin/sh\ncd ../..\nfind . -type f > "$HOME/output"\nexit 7\n')
        args = ["test", "-project", "App.xcodeproj", "-scheme", "App"]
        self.assertNotIn("not sent", self.run_client("xcodebuild", args))
        self.assertIn("./docs/plan.md", (self.home / "output").read_text())
        everything, _ = o.snapshot(root, True, "apps/apple/App.xcodeproj")
        with patch.object(o, "LIMIT", sum(len(data) for data, _ in everything.values()) - 1):
            printed = self.run_client("xcodebuild", args)
        self.assertIn("apps/apple/Screenshots, apps/website, design, docs", printed)
        self.assertIn("ARMADA_BUILD_MODE=local", printed)
        sent = (self.home / "output").read_text()
        self.assertIn("./fixtures/a.json", sent)
        self.assertNotIn("./docs/plan.md", sent)

    def worktree(self, name, *flags):
        git = ["git", "-c", "user.name=t", "-c", "user.email=t@example.com"]
        if sp.run([*git, "rev-parse", "-q", "--verify", "HEAD"], cwd=self.package,
                  stdout=sp.DEVNULL).returncode:
            sp.check_call([*git, "add", "."], cwd=self.package)
            sp.check_call([*git, "-c", "commit.gpgsign=false", "commit", "-qm", "first"],
                          cwd=self.package)
        path = self.home / name
        sp.check_call([*git, *flags, "worktree", "add", "-q", "--detach", str(path)],
                      cwd=self.package)
        return path

    def test_worktrees_share_an_approval(self):
        kit = self.package / "Packages/Kit"
        kit.mkdir(parents=True)
        (kit / "Package.swift").write_text("manifest")
        main = [str(kit)]
        first, second = self.worktree("first"), self.worktree("second")
        self.assertTrue(o.approved(first / "Packages/Kit", main))
        # Approved in a worktree: the main checkout and the other worktrees are covered too.
        for root in (kit, second / "Packages/Kit"):
            self.assertTrue(o.approved(root, [str(first / "Packages/Kit")]))
        # Another folder of the same repository is not.
        for root in (first, first / "Packages", first / "Sources", self.package):
            self.assertFalse(o.approved(root, main))

    def test_relative_worktree_links(self):
        linked = self.worktree("linked")
        entry = self.package / ".git/worktrees/linked"
        (linked / ".git").write_text(f"gitdir: {os.path.relpath(entry, linked)}\n")
        (entry / "gitdir").write_text(f"{os.path.relpath(linked / '.git', entry)}\n")
        self.assertTrue(o.approved(linked, [str(self.package)]))

    def test_repository_approval(self):
        kit = self.package / "Packages/Kit"
        kit.mkdir(parents=True)
        (kit / "Package.swift").write_text("manifest")
        linked = self.worktree("linked")
        repository = [str(self.package)]
        for root in (kit, self.package, linked, linked / "Packages/Kit"):
            self.assertTrue(o.approved(root, [], repository))
        # A repository of its own inside the approved one is another repository.
        nested = self.package / "nested"
        nested.mkdir()
        sp.check_call(["git", "init", "-q"], cwd=nested)
        self.assertFalse(o.approved(nested, [], repository))
        # Nor what the repository itself is sent without.
        hidden = self.package / ".tools/Kit"
        hidden.mkdir(parents=True)
        self.assertFalse(o.approved(hidden, [], repository))
        # A folder inside a repository, listed as one, approves nothing around it.
        self.assertFalse(o.approved(self.package, [], [str(kit)]))

    def test_replaced_approval(self):
        # The approved folder is gone, and a link to another repository took its name.
        clone = self.home / "clone"
        sp.check_call(["git", "clone", "-q", str(self.package), str(clone)])
        old = self.home / "old"
        old.symlink_to(clone)
        self.assertFalse(o.approved(clone, [str(old)], [str(old)]))

    def test_package_secrets(self):
        (self.package / "Sources/AuthKey.p8").write_text("private")
        with self.assertRaises(ValueError):
            o.snapshot(self.package)

    def test_named_folders(self):
        root = self.home / "named"
        (root / "App.xcodeproj").mkdir(parents=True)
        (root / "App").mkdir()
        names = ["App.xcodeproj/project.pbxproj", "App/a", "Dir/file"]
        project = root / names[0]
        for suffix, text, kept in (
                ("", "#!/bin/sh\ncat Dir/file", True), ("", "cat Dir/file", False),
                (".h", '#include "../Dir/file"', True), (".h", "// Dir/file", False),
                (".swift", '"""\n  Dir/file\n  """', True), (".swift", '#"{"a":"Dir/file"}"#', True),
                (".swift", r'"cd x\nDir/file"', True), (".swift", "// Dir/file", False),
                (".swift", '"com.example.dir"', False), (".swift", '"Dir-old Directory"', False),
                (".xcconfig", "FLAGS = -IDir", True), (".xcconfig", "FLAGS = -isystemDir", True)):
            names[1] = "App/a" + suffix
            project.write_text("path = App;")
            (root / names[1]).write_text(text)
            self.assertEqual("Dir/file" in o.needed(root, names, "App.xcodeproj")[0], kept, text)
        project.write_text(r'shellScript = "set -e\nDir/gen\n";')
        self.assertIn("Dir/file", o.needed(root, names, "App.xcodeproj")[0])
        # A pipe has no writer: reading it would never end.
        project.write_text("path = App;")
        os.mkfifo(root / "App/pipe.sh")
        o.needed(root, [names[0], "App/pipe.sh"], "App.xcodeproj")

    def app(self):
        """A repository laid out as the apps are, with a folder for each way one can be named."""
        root = self.home / "app"
        for name, text in {
                "README.md": "docs Screenshots",
                "apps/apple/App.xcodeproj/project.pbxproj": "path = App; relativePath = Packages/Kit;",
                "apps/apple/App.xcodeproj/xcshareddata/xcschemes/App.xcscheme": "../../Config/A.storekit",
                "apps/apple/App/App.swift": '// Screenshots, website\nlet id = "com.example.App.screenshots"',
                "apps/apple/Packages/Kit/Package.swift": '.package(path: "../../../../shared/Core")',
                "apps/apple/Config/A.storekit": "{}",
                "apps/apple/Screenshots/golden.png": "image",
                "apps/apple/Screenshots/make.sh": "cat ../../design/icon.svg",
                "shared/Core/Package.swift": "",
                "shared/Core/Tests/CoreTests/Fixture.swift": 'root.appending(path: "fixtures/a.json")',
                "fixtures/a.json": "{}",
                "docs/plan.md": "plan",
                "design/icon.svg": "svg",
                "été/note.txt": "kept, as a project file could spell it another way",
                "apps/website/src/index.astro": "page"}.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        sp.check_call(["git", "init", "-q"], cwd=root)
        return root

    def test_selective_snapshot(self):
        root, project = self.app(), "apps/apple/App.xcodeproj"
        everything, left_out = o.snapshot(root, True, project)
        self.assertEqual((len(everything), left_out), (15, []))
        total = sum(len(data) for data, _ in everything.values())
        with patch.object(o, "LIMIT", total - 1):
            files, left_out = o.snapshot(root, True, project)
            self.assertEqual(left_out, ["apps/apple/Screenshots", "apps/website", "design", "docs"])
            self.assertEqual(set(everything) - set(files), {
                "apps/apple/Screenshots/golden.png", "apps/apple/Screenshots/make.sh",
                "apps/website/src/index.astro", "design/icon.svg", "docs/plan.md"})
        # What the build names has to fit: nothing it needs is dropped to make it.
        with patch.object(o, "LIMIT", 20), self.assertRaises(ValueError):
            o.snapshot(root, True, project)

    def test_selective_snapshot_at_the_root(self):
        root = self.app()
        (root / "App.xcodeproj").mkdir()
        (root / "App.xcodeproj/project.pbxproj").write_text("path = shared;")
        files, _ = o.snapshot(root, True, "App.xcodeproj")
        with patch.object(o, "LIMIT", sum(len(data) for data, _ in files.values()) - 1):
            _, left_out = o.snapshot(root, True, "App.xcodeproj")
        self.assertEqual(left_out, ["apps", "design", "docs"])

    def test_removed_approval_covers_nothing(self):
        gone = self.worktree("gone")
        kept = self.worktree("kept")
        sp.check_call(["git", "worktree", "remove", "--force", str(gone)], cwd=self.package)
        self.assertFalse(o.approved(kept, [str(gone)]))
        # Never the repository above a folder that is no longer there.
        self.assertFalse(o.approved(self.package, [str(self.package / "gone")]))

    def test_borrowed_approval(self):
        linked = self.worktree("linked")
        paths = [str(self.package), str(linked)]
        entry = self.package / ".git/worktrees/linked"

        def other(name):
            path = self.home / name
            path.mkdir()
            return path
        clone = self.home / "clone"
        sp.check_call(["git", "clone", "-q", str(self.package), str(clone)])
        copied = other("copied")
        (copied / ".git").write_bytes((linked / ".git").read_bytes())
        link_to_file, link_to_dir = other("file"), other("dir")
        (link_to_file / ".git").symlink_to(linked / ".git")
        (link_to_dir / ".git").symlink_to(self.package / ".git")
        # A worktree entry of its own that names the approved repository as its common directory.
        forged = other("forged")
        own = forged / "worktrees/x"
        own.mkdir(parents=True)
        (forged / ".git").write_text(f"gitdir: {own}\n")
        (own / "gitdir").write_text(f"{forged / '.git'}\n")
        (own / "commondir").write_text(f"{self.package / '.git'}\n")
        # A repository that claims the approved checkout as one of its worktrees.
        claims = other("claims")
        sp.check_call(["git", "init", "-q"], cwd=claims)
        (claims / ".git/worktrees/x").mkdir(parents=True)
        (claims / ".git/worktrees/x/gitdir").write_text(f"{self.package / '.git'}\n")
        for root in (clone, copied, link_to_file, link_to_dir, forged, claims, self.home):
            self.assertFalse(o.approved(root, paths), root.name)
        # The real one still is, and stops being one once its repository points elsewhere.
        self.assertTrue(o.approved(linked, [str(self.package)]))
        (entry / "gitdir").write_text(f"{copied / '.git'}\n")
        self.assertFalse(o.approved(linked, [str(self.package)]))

    def test_disconnect(self):
        script = "import overflow as o; sys=o.sys; sys.exit(o.execute(['/bin/sleep','60'], '.'))"
        result = sp.run([sys.executable, "-B", "-c", script], input=b"", timeout=5,
                        cwd=Path(o.__file__).parent)
        self.assertEqual(result.returncode, 130)

    def test_loopback(self):
        linked = self.worktree("linked")
        args = ["test", "--package-path", str(self.package), "--filter", "A.*"]
        for content in ("first", "second"):
            self.input.write_text(content)
            self.run_client("swift", args)
            self.assertEqual((self.home / "output").read_text(), content)
            self.assertEqual(len(list(self.config.glob("workspaces/*/package"))), 1)
        # Only the main checkout is listed. Its worktree goes too, with a workspace of its own.
        args[2] = str(linked)
        for content, lists in (("third", dict(packages=[str(self.package)])),
                               ("fourth", dict(projects=[str(self.package)]))):
            self.approve(**lists)
            (linked / "Sources/test.swift").write_text(content)
            self.run_client("swift", args)
            self.assertEqual((self.home / "output").read_text(), content)
            self.assertEqual(len(list(self.config.glob("workspaces/*/package"))), 2)


if __name__ == "__main__":
    unittest.main()
