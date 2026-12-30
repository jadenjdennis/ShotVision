"""Writes ShotTracker.xcodeproj. Source folders are synchronized, so new files need no edit."""
from pathlib import Path

root = Path(__file__).parent / "ShotTracker.xcodeproj"


def i(n):
    return f"5A0000000000000000000{n:03d}"


def target(tid, name, group, phases, config_list, product, kind, deps="", packages=""):
    return f"""{tid} = {{isa = PBXNativeTarget; buildConfigurationList = {config_list}; buildPhases = ({phases}); buildRules = (); dependencies = ({deps}); fileSystemSynchronizedGroups = ({group}); packageProductDependencies = ({packages}); name = {name}; productName = {name}; productReference = {product}; productType = "com.apple.product-type.{kind}"; }};"""


def config(cid, name, settings):
    body = " ".join(f'{k} = "{v}";' for k, v in settings.items())
    return f"{cid} = {{isa = XCBuildConfiguration; buildSettings = {{{body}}}; name = {name}; }};"


def config_list(lid, debug, release):
    return f"{lid} = {{isa = XCConfigurationList; buildConfigurations = ({debug}, {release}); defaultConfigurationName = Release; }};"


project = {"SDKROOT": "iphoneos", "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "SWIFT_VERSION": "5.0",
           "CLANG_ENABLE_MODULES": "YES"}
app = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.jaden.ShotTracker",
       "TARGETED_DEVICE_FAMILY": "1", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
       "CODE_SIGN_STYLE": "Automatic", "GENERATE_INFOPLIST_FILE": "YES",
       "MARKETING_VERSION": "0.1", "CURRENT_PROJECT_VERSION": "1",
       "INFOPLIST_KEY_NSCameraUsageDescription": "The camera records your shooting session on this phone.",
       "INFOPLIST_KEY_NSMicrophoneUsageDescription": "The microphone hears your questions to the coach. The audio is never saved or sent.",
       "INFOPLIST_KEY_NSSpeechRecognitionUsageDescription": "Your questions to the coach are turned into text on this phone.",
       "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
       "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeRight",
       "INFOPLIST_KEY_UIRequiresFullScreen": "YES",
       "INFOPLIST_FILE": "Info.plist", "INFOPLIST_KEY_CFBundleDisplayName": "ShotVision",
       "INFOPLIST_KEY_LSSupportsOpeningDocumentsInPlace": "YES"}
tests = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.jaden.ShotTrackerTests",
         "GENERATE_INFOPLIST_FILE": "YES", "CODE_SIGN_STYLE": "Automatic",
         "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/ShotTracker.app/ShotTracker",
         "BUNDLE_LOADER": "$(TEST_HOST)"}

objects = [
    f"""{i(1)} = {{isa = PBXProject; buildConfigurationList = {i(10)}; compatibilityVersion = "Xcode 16.0"; mainGroup = {i(2)}; packageReferences = ({i(40)}); productRefGroup = {i(3)}; projectDirPath = ""; projectRoot = ""; targets = ({i(20)}, {i(30)}); }};""",
    f"""{i(2)} = {{isa = PBXGroup; children = ({i(4)}, {i(5)}, {i(6)}, {i(8)}, {i(3)}); sourceTree = "<group>"; }};""",
    f"""{i(3)} = {{isa = PBXGroup; children = ({i(21)}, {i(31)}); name = Products; sourceTree = "<group>"; }};""",
    f"""{i(4)} = {{isa = PBXFileSystemSynchronizedRootGroup; path = ShotTracker; sourceTree = "<group>"; }};""",
    f"""{i(5)} = {{isa = PBXFileSystemSynchronizedRootGroup; path = ShotTrackerTests; sourceTree = "<group>"; }};""",
    f"""{i(6)} = {{isa = PBXFileReference; lastKnownFileType = text.json; name = pipeline.json; path = ../config/pipeline.json; sourceTree = SOURCE_ROOT; }};""",
    f"{i(7)} = {{isa = PBXBuildFile; fileRef = {i(6)}; }};",
    f'{i(8)} = {{isa = PBXFileReference; lastKnownFileType = folder; path = KokoroVoice; sourceTree = "<group>"; }};',
    f"{i(9)} = {{isa = PBXBuildFile; fileRef = {i(8)}; }};",
    f'{i(40)} = {{isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/FluidInference/FluidAudio.git"; requirement = {{kind = exactVersion; version = 0.18.8; }}; }};',
    f"{i(41)} = {{isa = XCSwiftPackageProductDependency; package = {i(40)}; productName = FluidAudio; }};",
    f"{i(42)} = {{isa = PBXBuildFile; productRef = {i(41)}; }};",
    f"{i(21)} = {{isa = PBXFileReference; explicitFileType = wrapper.application; path = ShotTracker.app; sourceTree = BUILT_PRODUCTS_DIR; }};",
    f"{i(31)} = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = ShotTrackerTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};",
    f"{i(22)} = {{isa = PBXSourcesBuildPhase; files = (); }};",
    f"{i(23)} = {{isa = PBXFrameworksBuildPhase; files = ({i(42)}); }};",
    f"{i(24)} = {{isa = PBXResourcesBuildPhase; files = ({i(7)}, {i(9)}); }};",
    f"{i(32)} = {{isa = PBXSourcesBuildPhase; files = (); }};",
    f"{i(33)} = {{isa = PBXResourcesBuildPhase; files = (); }};",
    f"{i(34)} = {{isa = PBXContainerItemProxy; containerPortal = {i(1)}; proxyType = 1; remoteGlobalIDString = {i(20)}; remoteInfo = ShotTracker; }};",
    f"{i(35)} = {{isa = PBXTargetDependency; target = {i(20)}; targetProxy = {i(34)}; }};",
    target(i(20), "ShotTracker", i(4), f"{i(22)}, {i(23)}, {i(24)}", i(25), i(21), "application", packages=i(41)),
    target(i(30), "ShotTrackerTests", i(5), f"{i(32)}, {i(33)}", i(36), i(31), "bundle.unit-test", i(35)),
    config_list(i(10), i(11), i(12)),
    config(i(11), "Debug", {**project, "SWIFT_OPTIMIZATION_LEVEL": "-Onone", "ENABLE_TESTABILITY": "YES",
                            "ONLY_ACTIVE_ARCH": "YES", "DEBUG_INFORMATION_FORMAT": "dwarf"}),
    config(i(12), "Release", {**project, "SWIFT_COMPILATION_MODE": "wholemodule"}),
    config_list(i(25), i(26), i(27)),
    config(i(26), "Debug", app),
    config(i(27), "Release", app),
    config_list(i(36), i(37), i(38)),
    config(i(37), "Debug", tests),
    config(i(38), "Release", tests),
]

root.mkdir(exist_ok=True)
(root / "project.pbxproj").write_text(
    "// !$*UTF8*$!\n{\narchiveVersion = 1;\nobjectVersion = 77;\nobjects = {\n"
    + "\n".join(objects) + f"\n}};\nrootObject = {i(1)};\n}}\n")


def ref(tid, name, product):
    return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{tid}" '
            f'BuildableName="{product}" BlueprintName="{name}" '
            'ReferencedContainer="container:ShotTracker.xcodeproj"/>')


app_ref = ref(i(20), "ShotTracker", "ShotTracker.app")
test_ref = ref(i(30), "ShotTrackerTests", "ShotTrackerTests.xctest")
schemes = root / "xcshareddata" / "xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
(schemes / "ShotTracker.xcscheme").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme version="1.7">
 <BuildAction><BuildActionEntries><BuildActionEntry buildForRunning="YES" buildForTesting="YES">{app_ref}</BuildActionEntry></BuildActionEntries></BuildAction>
 <TestAction buildConfiguration="Debug"><Testables><TestableReference skipped="NO">{test_ref}</TestableReference></Testables></TestAction>
 <LaunchAction buildConfiguration="Release"><BuildableProductRunnable>{app_ref}</BuildableProductRunnable></LaunchAction>
</Scheme>
""")
