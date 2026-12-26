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
        files = o.snapshot(self.package, True)
        self.assertEqual(set(files), {"Package.swift", "Sources/test.swift"})
        (self.package / "signing.p12").write_text("private")
        with self.assertRaises(ValueError):
            o.snapshot(self.package, True)

    def test_unapproved_project(self):
        args = ["test", "-project", "Example.xcodeproj", "-scheme", "Example"]
        with patch.dict(os.environ), patch.object(os, "execv", side_effect=SystemExit) as run, \
                patch.object(sp, "Popen", side_effect=AssertionError("unexpected transfer")):
            with self.assertRaises(SystemExit):
                o.client("shim", self.settings, "xcodebuild", args)
            run.assert_called_once_with("shim", ["shim", "--as", "xcodebuild", *args])

    def test_disconnect(self):
        script = "import overflow as o; sys=o.sys; sys.exit(o.execute(['/bin/sleep','60'], '.'))"
        result = sp.run([sys.executable, "-B", "-c", script], input=b"", timeout=5,
                        cwd=Path(o.__file__).parent)
        self.assertEqual(result.returncode, 130)

    def test_loopback(self):
        # Replace only the SSH transport. Both peers use their normal protocol.
        popen = sp.Popen
        def transport(cmd, **kwargs):
            if cmd[0] == "/usr/bin/ssh":
                self.assertEqual(cmd[-2], "mini")
                cmd = [sys.executable, "-I", self.script, "--worker"]
                kwargs["env"] = dict(os.environ, HOME=str(self.home))
            return popen(cmd, **kwargs)
        args = ["test", "--package-path", str(self.package), "--filter", "A.*"]
        with patch.object(o, "HERE", self.config), patch.object(sp, "Popen", transport), \
                patch.object(os, "execv", side_effect=AssertionError("unexpected replay")):
            for content in ("first", "second"):
                self.input.write_text(content)
                self.assertEqual(o.client("shim", self.settings, "swift", args), 7)
                self.assertEqual((self.home / "output").read_text(), content)
                self.assertEqual(len(list(self.config.glob("workspaces/*/package"))), 1)


if __name__ == "__main__":
    unittest.main()
