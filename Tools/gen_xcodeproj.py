#!/usr/bin/env python3
"""Generate AnixartIOS.xcodeproj/project.pbxproj from the files on disk.

Usage: python3 Tools/gen_xcodeproj.py   (run from the repository root)
All .swift files under AnixartIOS/ are included in the single Aninami app target.
Run it again after adding files.
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = "AnixartIOS"
BUNDLE_ID = "io.github.x1whey.aninami"
PRODUCT = "Aninami"


def uid(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


def collect():
    files = []
    resources = []
    for base, dirs, names in os.walk(os.path.join(ROOT, SRC)):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(base, n)
            rel = os.path.relpath(p, os.path.join(ROOT, SRC))
            if n.endswith(".swift") or n.endswith(".xcstrings"):
                files.append(rel)
            elif n.endswith(".glsl"):
                resources.append(rel)
    return files, resources


def main():
    files, resources = collect()
    if not files:
        print("no Swift files")
        return 1
    product_ref = uid("product")
    proj_id = uid("project")
    target_id = uid("target")
    main_group = uid("main_group")
    src_group = uid("src_group")
    products_group = uid("products_group")
    sources_phase = uid("sources_phase")
    frameworks_phase = uid("frameworks_phase")
    resources_phase = uid("resources_phase")
    cfg_list_proj = uid("cfg_list_proj")
    cfg_list_target = uid("cfg_list_target")

    file_refs, build_files, source_entries = [], [], []
    for f in files:
        ref = uid("ref:" + f)
        bf = uid("bf:" + f)
        t = "text.json.xcstrings" if f.endswith(".xcstrings") else "sourcecode.swift"
        file_refs.append(f'  {ref} = {{isa = PBXFileReference; lastKnownFileType = {t}; path = "{f}"; sourceTree = "<group>";}};')
        build_files.append(f'  {bf} = {{isa = PBXBuildFile; fileRef = {ref};}};')
        source_entries.append(f"    {bf},")

    out = []
    out.append("// !$*UTF8*$!")
    out.append("{")
    out.append("\tarchiveVersion = 1;")
    out.append("\tclasses = {")
    out.append("\t};")
    out.append("\tobjectVersion = 56;")
    out.append("\tobjects = {")
    out.append("")
    resource_build_files, resource_entries = [], []
    for f in resources:
        ref = uid("ref:" + f)
        bf = uid("bf:" + f)
        file_refs.append(f'  {ref} = {{isa = PBXFileReference; lastKnownFileType = text; path = "{f}"; sourceTree = "<group>";}};')
        resource_build_files.append(f'  {bf} = {{isa = PBXBuildFile; fileRef = {ref};}};')
        resource_entries.append(f"    {bf},")

    out.append("/* Begin PBXBuildFile section */")
    out.extend(build_files)
    out.extend(resource_build_files)
    out.append("/* End PBXBuildFile section */")
    out.append("")
    out.append("/* Begin PBXFileReference section */")
    out.append(f'  {product_ref} = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {PRODUCT}.app; sourceTree = BUILT_PRODUCTS_DIR;}};')
    out.extend(file_refs)
    out.append("/* End PBXFileReference section */")
    out.append("")
    out.append("/* Begin PBXFrameworksBuildPhase section */")
    out.append(f"  {frameworks_phase} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;}};")
    out.append("/* End PBXFrameworksBuildPhase section */")
    out.append("")
    out.append("/* Begin PBXGroup section */")
    out.append(f'  {main_group} = {{isa = PBXGroup; children = ({src_group}, {products_group}); sourceTree = "<group>";}};')
    out.append(f'  {products_group} = {{isa = PBXGroup; children = ({product_ref}); name = Products; sourceTree = "<group>";}};')
    out.append(f'  {src_group} = {{isa = PBXGroup; children = (' + ", ".join(uid("ref:" + f) for f in files + resources) + f'); path = {SRC}; sourceTree = "<group>";}};')
    out.append("/* End PBXGroup section */")
    out.append("")
    out.append("/* Begin PBXNativeTarget section */")
    out.append(f'  {target_id} = {{isa = PBXNativeTarget; buildConfigurationList = {cfg_list_target}; buildPhases = ({sources_phase}, {frameworks_phase}, {resources_phase}); buildRules = (); dependencies = (); name = {PRODUCT}; productName = {PRODUCT}; productReference = {product_ref}; productType = "com.apple.product-type.application";}};')
    out.append("/* End PBXNativeTarget section */")
    out.append("")
    out.append("/* Begin PBXProject section */")
    out.append(f'  {proj_id} = {{isa = PBXProject; attributes = {{LastUpgradeCheck = 1600; BuildIndependentTargetsInParallel = 1;}}; buildConfigurationList = {cfg_list_proj}; compatibilityVersion = "Xcode 14.0"; developmentRegion = ru; hasScannedForEncodings = 0; knownRegions = (ru, en, Base); mainGroup = {main_group}; productRefGroup = {products_group}; projectDirPath = ""; projectRoot = ""; targets = ({target_id});}};')
    out.append("/* End PBXProject section */")
    out.append("")
    out.append("/* Begin PBXResourcesBuildPhase section */")
    out.append(f"  {resources_phase} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (")
    out.extend(resource_entries)
    out.append("); runOnlyForDeploymentPostprocessing = 0;};")
    out.append("/* End PBXResourcesBuildPhase section */")
    out.append("")
    out.append("/* Begin PBXSourcesBuildPhase section */")
    out.append(f"  {sources_phase} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (")
    out.extend(source_entries)
    out.append("); runOnlyForDeploymentPostprocessing = 0;};")
    out.append("/* End PBXSourcesBuildPhase section */")
    out.append("")
    out.append("/* Begin XCBuildConfiguration section */")
    common_proj = "SDKROOT = iphoneos; SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0;"
    out.append(f'  {uid("cfg_proj_debug")} = {{isa = XCBuildConfiguration; buildSettings = {{{common_proj}}}; name = Debug;}};')
    out.append(f'  {uid("cfg_proj_release")} = {{isa = XCBuildConfiguration; buildSettings = {{{common_proj}}}; name = Release;}};')
    target_settings = (
        f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}; PRODUCT_NAME = {PRODUCT}; "
        "SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0; TARGETED_DEVICE_FAMILY = 1; "
        "GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = AnixartIOS/Info.plist; "
        "CODE_SIGN_STYLE = Automatic; CURRENT_PROJECT_VERSION = 1; MARKETING_VERSION = 1.0; "
        "ENABLE_USER_SCRIPT_SANDBOXING = YES; "
        "FRAMEWORK_SEARCH_PATHS = \"$(SRCROOT)/libs\"; "
        "LD_RUNPATH_SEARCH_PATHS = \"$(inherited) @executable_path/Frameworks\"; "
        "OTHER_LDFLAGS = \"-framework Mpv\"; "
        "SWIFT_STRICT_CONCURRENCY = minimal;"
    )
    out.append(f'  {uid("cfg_target_debug")} = {{isa = XCBuildConfiguration; buildSettings = {{{target_settings} SWIFT_OPTIMIZATION_LEVEL = "-Onone";}}; name = Debug;}};')
    out.append(f'  {uid("cfg_target_release")} = {{isa = XCBuildConfiguration; buildSettings = {{{target_settings} SWIFT_OPTIMIZATION_LEVEL = "-O";}}; name = Release;}};')
    out.append("/* End XCBuildConfiguration section */")
    out.append("")
    out.append("/* Begin XCConfigurationList section */")
    out.append(f'  {cfg_list_proj} = {{isa = XCConfigurationList; buildConfigurations = ({uid("cfg_proj_debug")}, {uid("cfg_proj_release")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;}};')
    out.append(f'  {cfg_list_target} = {{isa = XCConfigurationList; buildConfigurations = ({uid("cfg_target_debug")}, {uid("cfg_target_release")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;}};')
    out.append("/* End XCConfigurationList section */")
    out.append("\t};")
    out.append(f"\trootObject = {proj_id};")
    out.append("}")

    proj_dir = os.path.join(ROOT, "AnixartIOS.xcodeproj")
    os.makedirs(os.path.join(proj_dir, "xcshareddata", "xcschemes"), exist_ok=True)
    with open(os.path.join(proj_dir, "project.pbxproj"), "w") as f:
        f.write("\n".join(out) + "\n")

    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target_id}" BuildableName = "{PRODUCT}.app" BlueprintName = "{PRODUCT}" ReferencedContainer = "container:AnixartIOS.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES"/>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target_id}" BuildableName = "{PRODUCT}.app" BlueprintName = "{PRODUCT}" ReferencedContainer = "container:AnixartIOS.xcodeproj"/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target_id}" BuildableName = "{PRODUCT}.app" BlueprintName = "{PRODUCT}" ReferencedContainer = "container:AnixartIOS.xcodeproj"/>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"/>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"/>
</Scheme>
'''
    with open(os.path.join(proj_dir, "xcshareddata", "xcschemes", PRODUCT + ".xcscheme"), "w") as f:
        f.write(scheme)
    print(f"generated project with {len(files)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
