#!/usr/bin/env python3
"""Builds the throwaway XCUITest project for full screen's Edge tab (Tests/uitest/EdgeUITests.swift), outside
Sill's own Xcode project: a dummy host app and a UI test bundle that launches me.saffer.sill by bundle id.

    python3 make_project.py OUT SWITCH_PORT CUT_PORT GONE_NAME

Writes OUT/EdgeTestConfig.swift with the ports and the display that goes, copies the two Swift sources, and writes
OUT/EdgeUITest.xcodeproj (project.pbxproj + shared scheme EdgeUITests). Prints the project path.
"""
import os, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))

IDS = {
    "project": "E0E0E0E0E0E0E0E0E0E000FF",
    "proj_list": "E0E0E0E0E0E0E0E0E0E00100", "proj_debug": "E0E0E0E0E0E0E0E0E0E00101", "proj_release": "E0E0E0E0E0E0E0E0E0E00102",
    "app_target": "E0E0E0E0E0E0E0E0E0E00201", "app_list": "E0E0E0E0E0E0E0E0E0E00202", "app_debug": "E0E0E0E0E0E0E0E0E0E00203",
    "app_release": "E0E0E0E0E0E0E0E0E0E00204", "app_sources": "E0E0E0E0E0E0E0E0E0E00205", "app_frameworks": "E0E0E0E0E0E0E0E0E0E00206",
    "app_resources": "E0E0E0E0E0E0E0E0E0E00207", "app_product": "E0E0E0E0E0E0E0E0E0E00208",
    "ui_target": "E0E0E0E0E0E0E0E0E0E00211", "ui_list": "E0E0E0E0E0E0E0E0E0E00212", "ui_debug": "E0E0E0E0E0E0E0E0E0E00213",
    "ui_release": "E0E0E0E0E0E0E0E0E0E00214", "ui_sources": "E0E0E0E0E0E0E0E0E0E00215", "ui_frameworks": "E0E0E0E0E0E0E0E0E0E00216",
    "ui_resources": "E0E0E0E0E0E0E0E0E0E00217", "ui_product": "E0E0E0E0E0E0E0E0E0E00218",
    "dependency": "E0E0E0E0E0E0E0E0E0E00221", "proxy": "E0E0E0E0E0E0E0E0E0E00222",
    "main_group": "E0E0E0E0E0E0E0E0E0E00301", "sources_group": "E0E0E0E0E0E0E0E0E0E00302", "products_group": "E0E0E0E0E0E0E0E0E0E00303",
    "ref_dummy": "E0E0E0E0E0E0E0E0E0E00401", "ref_tests": "E0E0E0E0E0E0E0E0E0E00402", "ref_config": "E0E0E0E0E0E0E0E0E0E00403",
    "bf_dummy": "E0E0E0E0E0E0E0E0E0E00501", "bf_tests": "E0E0E0E0E0E0E0E0E0E00502", "bf_config": "E0E0E0E0E0E0E0E0E0E00503",
}

COMMON = """				CODE_SIGN_IDENTITY = "-";
				CODE_SIGN_STYLE = Manual;
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
"""
APP = COMMON + """				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				PRODUCT_BUNDLE_IDENTIFIER = me.saffer.sill.uitesthost;
"""
UITEST = COMMON + """				PRODUCT_BUNDLE_IDENTIFIER = me.saffer.sill.edgeuitests;
				TEST_TARGET_NAME = DummyHost;
"""

def configs(prefix, extra, name):
    return f"""			{IDS[prefix + '_debug']} /* Debug */ = {{
				isa = XCBuildConfiguration;
				buildSettings = {{
{extra}				}};
				name = Debug;
			}};
			{IDS[prefix + '_release']} /* Release */ = {{
				isa = XCBuildConfiguration;
				buildSettings = {{
{extra}				}};
				name = Release;
			}};
"""

def project(root, out):
    I = IDS
    return f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
		{I['bf_dummy']} /* DummyApp.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {I['ref_dummy']} /* DummyApp.swift */; }};
		{I['bf_tests']} /* EdgeUITests.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {I['ref_tests']} /* EdgeUITests.swift */; }};
		{I['bf_config']} /* EdgeTestConfig.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {I['ref_config']} /* EdgeTestConfig.swift */; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{I['proxy']} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {I['project']} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {I['app_target']};
			remoteInfo = DummyHost;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
		{I['app_product']} /* DummyHost.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = DummyHost.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{I['ui_product']} /* EdgeUITests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = EdgeUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
		{I['ref_dummy']} /* DummyApp.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = DummyApp.swift; sourceTree = "<group>"; }};
		{I['ref_tests']} /* EdgeUITests.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = EdgeUITests.swift; sourceTree = "<group>"; }};
		{I['ref_config']} /* EdgeTestConfig.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = EdgeTestConfig.swift; sourceTree = "<group>"; }};
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{I['app_frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{I['ui_frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{I['main_group']} = {{
			isa = PBXGroup;
			children = (
				{I['sources_group']} /* Sources */,
				{I['products_group']} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{I['sources_group']} /* Sources */ = {{
			isa = PBXGroup;
			children = (
				{I['ref_dummy']} /* DummyApp.swift */,
				{I['ref_tests']} /* EdgeUITests.swift */,
				{I['ref_config']} /* EdgeTestConfig.swift */,
			);
			path = Sources;
			sourceTree = "<group>";
		}};
		{I['products_group']} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{I['app_product']} /* DummyHost.app */,
				{I['ui_product']} /* EdgeUITests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{I['app_target']} /* DummyHost */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {I['app_list']} /* Build configuration list for PBXNativeTarget "DummyHost" */;
			buildPhases = (
				{I['app_sources']} /* Sources */,
				{I['app_frameworks']} /* Frameworks */,
				{I['app_resources']} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = DummyHost;
			productName = DummyHost;
			productReference = {I['app_product']} /* DummyHost.app */;
			productType = "com.apple.product-type.application";
		}};
		{I['ui_target']} /* EdgeUITests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {I['ui_list']} /* Build configuration list for PBXNativeTarget "EdgeUITests" */;
			buildPhases = (
				{I['ui_sources']} /* Sources */,
				{I['ui_frameworks']} /* Frameworks */,
				{I['ui_resources']} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
				{I['dependency']} /* PBXTargetDependency */,
			);
			name = EdgeUITests;
			productName = EdgeUITests;
			productReference = {I['ui_product']} /* EdgeUITests.xctest */;
			productType = "com.apple.product-type.bundle.ui-testing";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{I['project']} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 2700;
				LastUpgradeCheck = 2700;
				TargetAttributes = {{
					{I['app_target']} = {{
						CreatedOnToolsVersion = 27.0;
					}};
					{I['ui_target']} = {{
						CreatedOnToolsVersion = 27.0;
						TestTargetID = {I['app_target']};
					}};
				}};
			}};
			buildConfigurationList = {I['proj_list']} /* Build configuration list for PBXProject "EdgeUITest" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = {I['main_group']};
			productRefGroup = {I['products_group']} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{I['app_target']} /* DummyHost */,
				{I['ui_target']} /* EdgeUITests */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{I['app_resources']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{I['ui_resources']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{I['app_sources']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{I['bf_dummy']} /* DummyApp.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{I['ui_sources']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{I['bf_tests']} /* EdgeUITests.swift in Sources */,
				{I['bf_config']} /* EdgeTestConfig.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{I['dependency']} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {I['app_target']} /* DummyHost */;
			targetProxy = {I['proxy']} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
			{I['proj_debug']} /* Debug */ = {{
				isa = XCBuildConfiguration;
				buildSettings = {{
					ALWAYS_SEARCH_USER_PATHS = NO;
					CLANG_ENABLE_MODULES = YES;
					CLANG_ENABLE_OBJC_ARC = YES;
					CODE_SIGN_IDENTITY = "-";
					CODE_SIGN_STYLE = Manual;
					ENABLE_TESTABILITY = YES;
					IPHONEOS_DEPLOYMENT_TARGET = 17.0;
					ONLY_ACTIVE_ARCH = YES;
					SDKROOT = iphoneos;
					SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
					SWIFT_OPTIMIZATION_LEVEL = "-Onone";
					SWIFT_VERSION = 5.0;
					TARGETED_DEVICE_FAMILY = "1,2";
				}};
				name = Debug;
			}};
			{I['proj_release']} /* Release */ = {{
				isa = XCBuildConfiguration;
				buildSettings = {{
					ALWAYS_SEARCH_USER_PATHS = NO;
					CLANG_ENABLE_MODULES = YES;
					CLANG_ENABLE_OBJC_ARC = YES;
					CODE_SIGN_IDENTITY = "-";
					CODE_SIGN_STYLE = Manual;
					IPHONEOS_DEPLOYMENT_TARGET = 17.0;
					SDKROOT = iphoneos;
					SWIFT_VERSION = 5.0;
					TARGETED_DEVICE_FAMILY = "1,2";
				}};
				name = Release;
			}};
{configs('app', APP, 'DummyHost')}{configs('ui', UITEST, 'EdgeUITests')}/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{I['proj_list']} /* Build configuration list for PBXProject "EdgeUITest" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['proj_debug']} /* Debug */,
				{I['proj_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		}};
		{I['app_list']} /* Build configuration list for PBXNativeTarget "DummyHost" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['app_debug']} /* Debug */,
				{I['app_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		}};
		{I['ui_list']} /* Build configuration list for PBXNativeTarget "EdgeUITests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['ui_debug']} /* Debug */,
				{I['ui_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {I['project']} /* Project object */;
}}
"""

SCHEME = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="E0E0E0E0E0E0E0E0E0E00201" BuildableName="DummyHost.app" BlueprintName="DummyHost" ReferencedContainer="container:EdgeUITest.xcodeproj"/>
         </BuildActionEntry>
         <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">
            <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="E0E0E0E0E0E0E0E0E0E00211" BuildableName="EdgeUITests.xctest" BlueprintName="EdgeUITests" ReferencedContainer="container:EdgeUITest.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES" shouldAutocreateTestPlan="YES">
      <Testables>
         <TestableReference skipped="NO">
            <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="E0E0E0E0E0E0E0E0E0E00211" BuildableName="EdgeUITests.xctest" BlueprintName="EdgeUITests" ReferencedContainer="container:EdgeUITest.xcodeproj"/>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="E0E0E0E0E0E0E0E0E0E00201" BuildableName="DummyHost.app" BlueprintName="DummyHost" ReferencedContainer="container:EdgeUITest.xcodeproj"/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="E0E0E0E0E0E0E0E0E0E00201" BuildableName="DummyHost.app" BlueprintName="DummyHost" ReferencedContainer="container:EdgeUITest.xcodeproj"/>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
"""

def main():
    out, switch_port, cut_port, gone = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    src = os.path.join(out, "Sources")
    os.makedirs(src, exist_ok=True)
    for name in ("DummyApp.swift", "EdgeUITests.swift"):
        shutil.copyfile(os.path.join(HERE, name), os.path.join(src, name))
    import json
    with open(os.path.join(src, "EdgeTestConfig.swift"), "w") as f:
        f.write("import Foundation\n\n/// Written by Tests/uitest/make_project.py at run time.\n"
                "enum EdgeTestConfig {\n"
                f"    static let switchPort = {switch_port}\n"
                f"    static let cutPort = {cut_port}\n"
                f"    static let goneName = {json.dumps(gone)}\n"
                "}\n")
    proj = os.path.join(out, "EdgeUITest.xcodeproj")
    os.makedirs(os.path.join(proj, "xcshareddata", "xcschemes"), exist_ok=True)
    with open(os.path.join(proj, "project.pbxproj"), "w") as f:
        f.write(project(out, out))
    with open(os.path.join(proj, "xcshareddata", "xcschemes", "EdgeUITests.xcscheme"), "w") as f:
        f.write(SCHEME)
    print(proj)

if __name__ == "__main__":
    main()