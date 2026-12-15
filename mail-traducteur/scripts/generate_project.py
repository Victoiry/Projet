#!/usr/bin/env python3
"""Generate the small, dependency-free Xcode project used by MailTrad."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'MailTrad.xcodeproj' / 'project.pbxproj'


def ident(number):
    return f'{number:024X}'


def quote(value):
    if value and not value.startswith('-') and all(c.isalnum() or c in '_./$-+' for c in value):
        return value
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"') + '"'


def obj(kind, fields):
    lines = [f'\t\t\tisa = {kind};']
    for key, value in fields.items():
        if isinstance(value, tuple):
            lines.append(f'\t\t\t{key} = (')
            lines.extend(f'\t\t\t\t{quote(item)},' for item in value)
            lines.append('\t\t\t);')
        elif isinstance(value, dict):
            lines.append(f'\t\t\t{key} = {{')
            for k, v in value.items():
                if isinstance(v, tuple):
                    lines.append(f'\t\t\t\t{quote(k)} = (')
                    lines.extend(f'\t\t\t\t\t{quote(item)},' for item in v)
                    lines.append('\t\t\t\t);')
                else:
                    lines.append(f'\t\t\t\t{quote(k)} = {quote(v)};')
            lines.append('\t\t\t};')
        else:
            lines.append(f'\t\t\t{key} = {quote(value)};')
    return '\n'.join(lines)


objects = {}
comments = {}


def add(number, kind, fields, comment=''):
    key = ident(number)
    objects[key] = obj(kind, fields)
    comments[key] = comment
    return key


# Stable IDs make diffs readable and the project reproducible.
project = add(1, 'PBXProject', {
    'buildConfigurationList': ident(80), 'compatibilityVersion': 'Xcode 15.0', 'developmentRegion': 'fr',
    'hasScannedForEncodings': '0', 'knownRegions': ('en', 'fr', 'Base'), 'mainGroup': ident(10),
    'productRefGroup': ident(15), 'projectDirPath': '', 'projectRoot': '', 'targets': (ident(100), ident(200)),
}, 'Project object')
add(10, 'PBXGroup', {'children': (ident(11), ident(12), ident(13), ident(14), ident(15), ident(16)), 'sourceTree': '<group>'}, 'MailTrad')
add(11, 'PBXGroup', {'children': (ident(101), ident(102), ident(103), ident(104), ident(105)), 'name': 'Host', 'path': 'Host', 'sourceTree': '<group>'}, 'Host')
add(12, 'PBXGroup', {'children': (ident(201), ident(202), ident(203)), 'name': 'Extension', 'path': 'Extension', 'sourceTree': '<group>'}, 'Extension')
add(13, 'PBXGroup', {'children': (ident(301), ident(302)), 'name': 'Shared', 'path': 'Shared', 'sourceTree': '<group>'}, 'Shared')
add(14, 'PBXGroup', {'children': (ident(401), ident(402)), 'name': 'Resources', 'path': 'Resources', 'sourceTree': '<group>'}, 'Resources')
add(15, 'PBXGroup', {'children': (ident(501), ident(502)), 'name': 'Products', 'sourceTree': '<group>'}, 'Products')

files = {
    101: ('MailTradApp.swift', 'sourcecode.swift'), 102: ('TranslationCoordinator.swift', 'sourcecode.swift'),
    103: ('SettingsView.swift', 'sourcecode.swift'), 104: ('Info.plist', 'text.plist.xml'), 105: ('Host.entitlements', 'text.plist.entitlements'),
    201: ('MailTradExtension.swift', 'sourcecode.swift'), 202: ('Info.plist', 'text.plist.xml'),
    203: ('Extension.entitlements', 'text.plist.entitlements'), 301: ('Core.swift', 'sourcecode.swift'),
    302: ('Bridge.swift', 'sourcecode.swift'), 401: ('mailtrad-core.js', 'sourcecode.javascript'),
    402: ('Assets.xcassets', 'folder.assetcatalog'),
}
for number, (path, kind) in files.items():
    add(number, 'PBXFileReference', {'lastKnownFileType': kind, 'path': path, 'sourceTree': '<group>'}, path)
add(501, 'PBXFileReference', {'explicitFileType': 'wrapper.application', 'includeInIndex': '0', 'path': 'MailTrad.app', 'sourceTree': 'BUILT_PRODUCTS_DIR'}, 'MailTrad.app')
add(502, 'PBXFileReference', {'explicitFileType': 'wrapper.app-extension', 'includeInIndex': '0', 'path': 'MailTradExtension.appex', 'sourceTree': 'BUILT_PRODUCTS_DIR'}, 'MailTradExtension.appex')

frameworks = {600: 'AppKit', 601: 'SwiftUI', 602: 'MailKit', 603: 'JavaScriptCore', 604: 'CryptoKit', 605: 'NaturalLanguage', 606: 'Translation', 607: 'ServiceManagement', 608: 'Carbon', 609: 'Combine'}
add(16, 'PBXGroup', {'children': tuple(ident(number) for number in frameworks), 'name': 'Frameworks', 'sourceTree': '<group>'}, 'Frameworks')
for number, name in frameworks.items():
    add(number, 'PBXFileReference', {'lastKnownFileType': 'wrapper.framework', 'name': name + '.framework', 'path': 'System/Library/Frameworks/' + name + '.framework', 'sourceTree': 'SDKROOT'}, name + '.framework')

build_files = {}


def build(number, ref, comment, settings=None):
    fields = {'fileRef': ident(ref)}
    if settings:
        fields['settings'] = {'ATTRIBUTES': '(RemoveHeadersOnCopy, )'} if settings == 'embed' else settings
    build_files[number] = add(number, 'PBXBuildFile', fields, comment)


for number, ref, comment in [(1101, 101, 'MailTradApp.swift'), (1102, 102, 'TranslationCoordinator.swift'), (1103, 103, 'SettingsView.swift'), (1104, 301, 'Core.swift'), (1105, 302, 'Bridge.swift'), (1106, 401, 'mailtrad-core.js'), (1107, 402, 'Assets.xcassets'), (1108, 502, 'MailTradExtension.appex'), (2101, 201, 'MailTradExtension.swift'), (2102, 301, 'Core.swift'), (2103, 302, 'Bridge.swift'), (2104, 401, 'mailtrad-core.js')]:
    build(number, ref, comment, 'embed' if number == 1108 else None)
for number, framework in frameworks.items():
    build(number + 1000, number, framework + '.framework')
    if framework in ('MailKit', 'JavaScriptCore', 'CryptoKit'):
        build(number + 2000, number, framework + '.framework')

add(120, 'PBXSourcesBuildPhase', {'buildActionMask': '2147483647', 'files': tuple(ident(n) for n in (1101, 1102, 1103, 1104, 1105)), 'runOnlyForDeploymentPostprocessing': '0'}, 'Sources')
add(121, 'PBXFrameworksBuildPhase', {'buildActionMask': '2147483647', 'files': tuple(ident(n + 1000) for n in frameworks), 'runOnlyForDeploymentPostprocessing': '0'}, 'Frameworks')
add(122, 'PBXResourcesBuildPhase', {'buildActionMask': '2147483647', 'files': (ident(1106), ident(1107)), 'runOnlyForDeploymentPostprocessing': '0'}, 'Resources')
add(123, 'PBXCopyFilesBuildPhase', {'buildActionMask': '2147483647', 'dstPath': '', 'dstSubfolderSpec': '13', 'files': (ident(1108),), 'name': 'Embed Foundation Extensions', 'runOnlyForDeploymentPostprocessing': '0'}, 'Embed Foundation Extensions')
add(220, 'PBXSourcesBuildPhase', {'buildActionMask': '2147483647', 'files': tuple(ident(n) for n in (2101, 2102, 2103)), 'runOnlyForDeploymentPostprocessing': '0'}, 'Sources')
add(221, 'PBXFrameworksBuildPhase', {'buildActionMask': '2147483647', 'files': tuple(ident(n + 2000) for n in (602, 603, 604)), 'runOnlyForDeploymentPostprocessing': '0'}, 'Frameworks')
add(222, 'PBXResourcesBuildPhase', {'buildActionMask': '2147483647', 'files': (ident(2104),), 'runOnlyForDeploymentPostprocessing': '0'}, 'Resources')
add(130, 'PBXContainerItemProxy', {'containerPortal': ident(1), 'proxyType': '1', 'remoteGlobalIDString': ident(200), 'remoteInfo': 'MailTradExtension'}, 'PBXContainerItemProxy')
add(131, 'PBXTargetDependency', {'target': ident(200), 'targetProxy': ident(130)}, 'PBXTargetDependency')

add(100, 'PBXNativeTarget', {'buildConfigurationList': ident(81), 'buildPhases': (ident(120), ident(121), ident(122), ident(123)), 'buildRules': (), 'dependencies': (ident(131),), 'name': 'MailTrad', 'productName': 'MailTrad', 'productReference': ident(501), 'productType': 'com.apple.product-type.application'}, 'MailTrad')
add(200, 'PBXNativeTarget', {'buildConfigurationList': ident(82), 'buildPhases': (ident(220), ident(221), ident(222)), 'buildRules': (), 'dependencies': (), 'name': 'MailTradExtension', 'productName': 'MailTradExtension', 'productReference': ident(502), 'productType': 'com.apple.product-type.app-extension'}, 'MailTradExtension')

project_common = {'ALWAYS_SEARCH_USER_PATHS': 'NO', 'ARCHS': '$(ARCHS_STANDARD)', 'CLANG_ENABLE_MODULES': 'YES', 'CLANG_ENABLE_OBJC_ARC': 'YES', 'CODE_SIGN_IDENTITY': '-', 'CODE_SIGN_STYLE': 'Manual', 'COPY_PHASE_STRIP': 'NO', 'DEBUG_INFORMATION_FORMAT': 'dwarf', 'ENABLE_HARDENED_RUNTIME': 'YES', 'MACOSX_DEPLOYMENT_TARGET': '15.0', 'SDKROOT': 'macosx', 'SUPPORTED_PLATFORMS': 'macosx', 'SWIFT_STRICT_CONCURRENCY': 'minimal', 'SWIFT_VERSION': '5.0'}
add(70, 'XCBuildConfiguration', {'buildSettings': dict(project_common, DEBUG_INFORMATION_FORMAT='dwarf', ONLY_ACTIVE_ARCH='YES', SWIFT_OPTIMIZATION_LEVEL='-Onone'), 'name': 'Debug'}, 'Debug')
add(71, 'XCBuildConfiguration', {'buildSettings': dict(project_common, DEBUG_INFORMATION_FORMAT='dwarf-with-dsym', ONLY_ACTIVE_ARCH='NO', SWIFT_OPTIMIZATION_LEVEL='-O'), 'name': 'Release'}, 'Release')
host = {'ASSETCATALOG_COMPILER_APPICON_NAME': 'AppIcon', 'CODE_SIGN_ENTITLEMENTS': 'Host/Host.entitlements', 'COMBINE_HIDPI_IMAGES': 'YES', 'GENERATE_INFOPLIST_FILE': 'NO', 'INFOPLIST_FILE': 'Host/Info.plist', 'LD_RUNPATH_SEARCH_PATHS': '$(inherited) @executable_path/../Frameworks', 'PRODUCT_BUNDLE_IDENTIFIER': 'com.victoiry.mailtrad', 'PRODUCT_NAME': 'MailTrad', 'SWIFT_EMIT_LOC_STRINGS': 'YES'}
extension = {'APPLICATION_EXTENSION_API_ONLY': 'YES', 'CODE_SIGN_ENTITLEMENTS': 'Extension/Extension.entitlements', 'ENABLE_APP_SANDBOX': 'YES', 'GENERATE_INFOPLIST_FILE': 'NO', 'INFOPLIST_FILE': 'Extension/Info.plist', 'LD_RUNPATH_SEARCH_PATHS': '$(inherited) @executable_path/../Frameworks @executable_path/../../../../Frameworks', 'OTHER_LDFLAGS': ('-Xlinker', '-e', '-Xlinker', '_NSExtensionMain'), 'PRODUCT_BUNDLE_IDENTIFIER': 'com.victoiry.mailtrad.extension', 'PRODUCT_NAME': 'MailTradExtension', 'SKIP_INSTALL': 'YES'}
add(72, 'XCBuildConfiguration', {'buildSettings': host, 'name': 'Debug'}, 'Debug')
add(73, 'XCBuildConfiguration', {'buildSettings': host, 'name': 'Release'}, 'Release')
add(74, 'XCBuildConfiguration', {'buildSettings': extension, 'name': 'Debug'}, 'Debug')
add(75, 'XCBuildConfiguration', {'buildSettings': extension, 'name': 'Release'}, 'Release')
add(80, 'XCConfigurationList', {'buildConfigurations': (ident(70), ident(71)), 'defaultConfigurationIsVisible': '0', 'defaultConfigurationName': 'Release'}, 'Build configuration list for PBXProject MailTrad')
add(81, 'XCConfigurationList', {'buildConfigurations': (ident(72), ident(73)), 'defaultConfigurationIsVisible': '0', 'defaultConfigurationName': 'Release'}, 'Build configuration list for PBXNativeTarget MailTrad')
add(82, 'XCConfigurationList', {'buildConfigurations': (ident(74), ident(75)), 'defaultConfigurationIsVisible': '0', 'defaultConfigurationName': 'Release'}, 'Build configuration list for PBXNativeTarget MailTradExtension')

# PBXBuildFile settings must retain OpenStep list syntax, not quoted strings.
objects[ident(1108)] = objects[ident(1108)].replace('ATTRIBUTES = "(RemoveHeadersOnCopy, )";', 'ATTRIBUTES = (RemoveHeadersOnCopy, );')

sections = {}
for key, value in objects.items():
    kind = value.split('isa = ', 1)[1].split(';', 1)[0]
    sections.setdefault(kind, []).append((key, value))

lines = ['// !$*UTF8*$!', '{', '\tarchiveVersion = 1;', '\tclasses = {};', '\tobjectVersion = 60;', '\tobjects = {', '']
for kind, entries in sections.items():
    lines.append(f'/* Begin {kind} section */')
    for key, value in sorted(entries):
        comment = comments.get(key, '')
        suffix = f' /* {comment} */' if comment else ''
        lines.append(f'\t\t{key}{suffix} = {{')
        lines.append(value)
        lines.append('\t\t};')
    lines.extend([f'/* End {kind} section */', ''])
lines.extend(['\t};', f'\trootObject = {project} /* Project object */;', '}'])
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
