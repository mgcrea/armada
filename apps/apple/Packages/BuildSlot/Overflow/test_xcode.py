import os
import tempfile
import unittest

import overflow as o

BASE = ["-project", "Foo.xcodeproj", "-scheme", "Foo"]


def test(*extra):
    return ["test", *BASE, *extra]


def build(*extra):
    return ["build", *BASE, *extra]


class XcodeRequestTests(unittest.TestCase):
    def setUp(self):
        # A pure parser: run from an empty directory so any file check would fail.
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        cwd = os.getcwd()
        self.addCleanup(os.chdir, cwd)
        os.chdir(tmp.name)

    def accepts(self, args, expected=None, verify=False):
        before = list(args)
        result = o.xcode_request(args, verify)
        self.assertEqual(args, before, "input must not be mutated")
        self.assertIsInstance(result, list)
        self.assertTrue(all(isinstance(a, str) for a in result))
        self.assertEqual(result, before if expected is None else expected)
        return result

    def rejects(self, args, verify=True):
        with self.assertRaises(ValueError, msg=repr(args)):
            o.xcode_request(args, verify)

    def test_minimal_test(self):
        for verify in (False, True):
            self.accepts(test(), verify=verify)

    def test_all_optional_flags(self):
        self.accepts(test("-destination", "platform=macOS", "-configuration", "Debug",
                          "-only-testing:FooTests/SomeTest", "CODE_SIGNING_ALLOWED=NO"))

    def test_strips_derived_data_path(self):
        self.accepts(test("-derivedDataPath", ".build"), test())
        self.accepts(["test", "-derivedDataPath", ".build", *BASE,
                      "-destination", "platform=macOS"],
                     test("-destination", "platform=macOS"))
        result = o.xcode_request(test("-derivedDataPath", ".build"), False)
        self.assertNotIn("-derivedDataPath", result)
        self.assertNotIn(".build", result)

    def test_build_requires_verify_and_no_signing(self):
        self.accepts(build("CODE_SIGNING_ALLOWED=NO"), verify=True)
        self.accepts(build("-derivedDataPath", ".build", "-destination", "platform=macOS",
                           "-configuration", "Debug", "CODE_SIGNING_ALLOWED=NO"),
                     build("-destination", "platform=macOS", "-configuration", "Debug",
                           "CODE_SIGNING_ALLOWED=NO"), verify=True)
        self.rejects(build("CODE_SIGNING_ALLOWED=NO"), verify=False)
        self.rejects(build(), verify=True)
        self.rejects(build(), verify=False)
        self.rejects(build("CODE_SIGNING_ALLOWED=YES"), verify=True)

    def test_first_action(self):
        for args in ([], ["archive", *BASE], ["clean", *BASE], ["analyze", *BASE],
                     ["test-without-building", *BASE], ["build-for-testing", *BASE],
                     [*BASE, "test"], ["-scheme", "Foo", "test", "-project", "Foo.xcodeproj"],
                     ["Test", *BASE], ["", *BASE]):
            self.rejects(args)

    def test_extra_actions(self):
        for extra in ("build", "test", "archive", "clean", "analyze", "test-without-building"):
            self.rejects(test(extra))
            self.rejects(build("CODE_SIGNING_ALLOWED=NO", extra))

    def test_required_project_and_scheme(self):
        for args in (["test"], ["test", "-project", "Foo.xcodeproj"], ["test", "-scheme", "Foo"],
                     ["build", "-project", "Foo.xcodeproj", "CODE_SIGNING_ALLOWED=NO"]):
            self.rejects(args)

    def test_workspace(self):
        self.rejects(["test", "-workspace", "Foo.xcworkspace", "-scheme", "Foo"])
        self.rejects(test("-workspace", "Foo.xcworkspace"))
        self.rejects(["test", "-project", "Foo.xcworkspace", "-scheme", "Foo"])

    def test_project_path(self):
        for project in ("/tmp/Foo.xcodeproj", "/Foo.xcodeproj", "../Foo.xcodeproj",
                        "Sub/../../Foo.xcodeproj", "..", "~/Foo.xcodeproj",
                        "Foo", "Foo.xcodeproj/../Bar.xcodeproj", ""):
            self.rejects(["test", "-project", project, "-scheme", "Foo"])

    def test_missing_or_flag_values(self):
        for args in (["test", "-project", "Foo.xcodeproj", "-scheme"],
                     ["test", "-scheme", "Foo", "-project"],
                     ["test", "-project", "-scheme", "Foo"],
                     ["test", "-scheme", "-project", "Foo.xcodeproj"],
                     test("-derivedDataPath"), test("-destination"), test("-configuration")):
            self.rejects(args)

    def test_duplicate_flags(self):
        self.rejects(test("-scheme", "Bar"))
        self.rejects(test("-project", "Bar.xcodeproj"))
        self.rejects(test("-destination", "platform=macOS", "-destination", "platform=macOS"))

    def test_result_bundle_and_archive_flags(self):
        for extra in (["-resultBundlePath", "out.xcresult"], ["-archivePath", "Foo.xcarchive"],
                      ["-exportArchive"], ["-exportPath", "out"]):
            self.rejects(test(*extra))

    def test_signing(self):
        for extra in (["CODE_SIGNING_ALLOWED=YES"], ["CODE_SIGN_IDENTITY=Apple Development"],
                      ["CODE_SIGN_IDENTITY=-"], ["DEVELOPMENT_TEAM=ABCDE12345"],
                      ["PROVISIONING_PROFILE_SPECIFIER=Foo"], ["CODE_SIGN_STYLE=Automatic"],
                      ["-allowProvisioningUpdates"], ["-allowProvisioningDeviceRegistration"],
                      ["-authenticationKeyPath", "key.p8"]):
            self.rejects(test(*extra))

    def test_arbitrary_settings_and_flags(self):
        for extra in (["OTHER_SWIFT_FLAGS=-DFOO"], ["SWIFT_ACTIVE_COMPILATION_CONDITIONS=X"],
                      ["ONLY_ACTIVE_ARCH=NO"], ["CODE_SIGNING_ALLOWED"], ["=NO"],
                      ["-xcconfig", "Foo.xcconfig"], ["-toolchain", "swift"],
                      ["-sdk", "iphonesimulator"], ["-target", "Foo"], ["-alltargets"],
                      ["-testPlan", "Plan"], ["-xctestrun", "Foo.xctestrun"],
                      ["-IDEPackageSupportUseBuiltinSCM=YES"], ["-clonedSourcePackagesDirPath", "x"],
                      ["-packageCachePath", "x"], ["--", "foo"], ["-"], ["stray"]):
            self.rejects(test(*extra))

    def test_destination(self):
        for destination in ("platform=iOS Simulator,name=iPhone 16", "platform=iOS Simulator",
                            "platform=iOS,id=00008110", "platform=visionOS Simulator",
                            "platform=tvOS Simulator,name=Apple TV", "id=1234",
                            "generic/platform=iOS", "platform=macOS;rm -rf /", ""):
            self.rejects(test("-destination", destination))


if __name__ == "__main__":
    unittest.main()
