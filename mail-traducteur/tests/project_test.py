import json
import os
import plistlib
import re
import struct
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ProjectTests(unittest.TestCase):
    def test_host_and_extension_plists(self):
        with (ROOT / 'Host/Info.plist').open('rb') as f:
            host = plistlib.load(f)
        with (ROOT / 'Extension/Info.plist').open('rb') as f:
            extension = plistlib.load(f)
        self.assertEqual(host['CFBundlePackageType'], 'APPL')
        self.assertEqual(host['CFBundleURLTypes'][0]['CFBundleURLSchemes'], ['mailtrad'])
        self.assertEqual(host['NSPrincipalClass'], 'NSApplication')
        self.assertEqual(host['CFBundleIconName'], 'AppIcon')
        self.assertEqual(extension['CFBundlePackageType'], 'XPC!')
        self.assertEqual(extension['NSExtension']['NSExtensionPointIdentifier'], 'com.apple.email.extension')
        self.assertEqual(extension['NSExtension']['NSExtensionPrincipalClass'], 'MailTradExtension')
        self.assertEqual(extension['NSExtension']['NSExtensionAttributes']['MEExtensionCapabilities'], ['MEMessageSecurityHandler'])

    def test_extension_is_sandboxed_but_host_is_not(self):
        with (ROOT / 'Extension/Extension.entitlements').open('rb') as f:
            extension = plistlib.load(f)
        with (ROOT / 'Host/Host.entitlements').open('rb') as f:
            host = plistlib.load(f)
        self.assertTrue(extension['com.apple.security.app-sandbox'])
        self.assertTrue(extension['com.apple.security.cs.allow-jit'])
        self.assertNotIn('com.apple.security.app-sandbox', host)

    def test_project_references_and_embed_phase(self):
        project = (ROOT / 'MailTrad.xcodeproj/project.pbxproj').read_text()
        self.assertIn('com.apple.product-type.app-extension', project)
        self.assertIn('Embed Foundation Extensions', project)
        self.assertIn('NSExtensionMain', project)
        self.assertIn('Combine.framework', project)
        self.assertIn('MailTradExtension.appex', project)
        self.assertIn('MACOSX_DEPLOYMENT_TARGET = 15.0;', project)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER = com.victoiry.mailtrad.extension;', project)
        ids = re.findall(r'^\s*([A-F0-9]{24}) /\*.*?\*/ = \{', project, re.M)
        self.assertEqual(len(ids), len(set(ids)))
        for ref in re.findall(r'\b([A-F0-9]{24})\b', project):
            if ref != '000000000000000000000001':
                self.assertIn(ref, ids)

    def test_scheme_and_icons(self):
        scheme = ET.parse(ROOT / 'MailTrad.xcodeproj/xcshareddata/xcschemes/MailTrad.xcscheme')
        self.assertEqual(scheme.getroot().tag, 'Scheme')
        icon = ROOT / 'Resources/Assets.xcassets/AppIcon.appiconset'
        data = json.loads((icon / 'Contents.json').read_text())
        for image in data['images']:
            path = icon / image['filename']
            self.assertTrue(path.exists(), image['filename'])
            with path.open('rb') as f:
                header = f.read(24)
            self.assertEqual(header[:8], b'\x89PNG\r\n\x1a\n')
            width, height = struct.unpack('>II', header[16:24])
            self.assertEqual(width, height)

    def test_packaging_contract(self):
        build = (ROOT / 'scripts/build.sh').read_text()
        package = (ROOT / 'scripts/package.sh').read_text()
        workflow = (ROOT.parent / '.github/workflows/mailtrad.yml').read_text()
        for script in ('build.sh', 'package.sh', 'test.sh'):
            self.assertTrue(os.access(ROOT / 'scripts' / script, os.X_OK), script)
        self.assertIn("ARCHS='arm64 x86_64'", build)
        self.assertIn('ONLY_ACTIVE_ARCH=NO', build)
        self.assertIn('lipo -archs', build)
        self.assertIn('scripts/package.sh', build)
        self.assertIn('hdiutil create -volname', package)
        self.assertIn('-format UDZO', package)
        self.assertIn('hdiutil verify', package)
        self.assertIn('ln -s /Applications', package)
        self.assertIn('MailTrad-macOS.dmg', workflow)
        self.assertIn('MailTrad-macOS.dmg.sha256', workflow)
        self.assertIn('runs-on: macos-15-intel', workflow)
        self.assertIn('actions/upload-artifact@v6', workflow)
        self.assertIn('mailtrad-v1.0.0', workflow)
        self.assertIn('inputs.publish', workflow)

    def test_packaging_with_mocked_macos_tools(self):
        if os.name != 'posix':
            self.skipTest('Shell packaging is tested on POSIX systems')
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            tools = tmp / 'bin'
            tools.mkdir()
            app = tmp / 'MailTrad.app'
            for path in ('Contents/MacOS/MailTrad', 'Contents/PlugIns/MailTradExtension.appex/Contents/MacOS/MailTradExtension'):
                file = app / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text('fake executable')
                file.chmod(0o755)
            for path in ('Contents/Resources/mailtrad-core.js', 'Contents/PlugIns/MailTradExtension.appex/Contents/Resources/mailtrad-core.js'):
                file = app / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text('fake resource')
            scripts = {
                'uname': '#!/bin/sh\nprintf "Darwin\\n"\n',
                'codesign': '#!/bin/sh\nprintf "codesign %s\\n" "$*" >> "$MOCK_LOG"\n',
                'ditto': '#!/bin/sh\nif [ "$1" = "-c" ]; then for last; do :; done; printf "mock zip\\n" > "$last"; else cp -R "$1" "$2"; fi\n',
                'hdiutil': '''#!/bin/sh
printf 'hdiutil %s\n' "$*" >> "$MOCK_LOG"
case "$1" in
  create)
    shift
    while [ "$#" -gt 0 ]; do
      case "$1" in -srcfolder) src="$2"; shift 2;; -ov) out="$2"; shift 2;; *) shift;; esac
    done
    cp -R "$src" "$MOCK_VOLUME_SOURCE"
    printf 'mock dmg\n' > "$out" ;;
  verify) test -f "$2" ;;
  attach)
    shift
    while [ "$#" -gt 0 ]; do
      case "$1" in -mountpoint) mount="$2"; shift 2;; *) shift;; esac
    done
    cp -R "$MOCK_VOLUME_SOURCE/." "$mount/" ;;
  detach) exit 0 ;;
  *) exit 1 ;;
esac
''',
            }
            for name, script in scripts.items():
                file = tools / name
                file.write_text(script)
                file.chmod(0o755)
            output = tmp / 'output'
            log = tmp / 'commands.log'
            env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ['PATH'], MOCK_LOG=str(log), MOCK_VOLUME_SOURCE=str(output / 'volume-source'))
            result = subprocess.run(['bash', str(ROOT / 'scripts/package.sh'), str(app), str(output)], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue((output / 'MailTrad-macOS.dmg').is_file())
            self.assertTrue((output / 'MailTrad-macOS.zip').is_file())
            checksum = (output / 'MailTrad-macOS.dmg.sha256').read_text()
            self.assertRegex(checksum, r'^[0-9a-f]{64}  MailTrad-macOS\.dmg\n$')
            self.assertFalse(list(output.glob('.mailtrad-stage.*')))
            commands = log.read_text()
            self.assertIn('hdiutil create -volname MailTrad', commands)
            self.assertIn('hdiutil verify', commands)
            self.assertIn('hdiutil attach', commands)
            self.assertIn('hdiutil detach', commands)
            self.assertIn('codesign --verify --deep --strict', commands)

    def test_click_to_translate_contract(self):
        """Le premier affichage doit proposer Traduire avant tout cache."""
        extension = (ROOT / 'Extension/MailTradExtension.swift').read_text()
        coordinator = (ROOT / 'Host/TranslationCoordinator.swift').read_text()
        settings = (ROOT / 'Host/SettingsView.swift').read_text()
        bridge = (ROOT / 'Shared/Bridge.swift').read_text()

        # Le défaut initial renvoyait nil tant que le cache traduit était vide.
        self.assertIn('let requested = bridge.manual(key, variant: variant)', extension)
        self.assertIn('let hasTranslation = requested && translated != nil', extension)
        self.assertIn('selected = original ? data : translated', extension)
        self.assertIn('primaryActionTitle: "Traduire"', extension)
        self.assertIn('bridge.requestManual(value.key, variant: value.variant)', extension)
        self.assertIn('bridge.manual(request.key, variant: request.variant)', coordinator)
        self.assertIn('static let requestVersion = 1', bridge)
        self.assertIn('.translationTask(coordinator.configuration)', settings)

    def test_host_window_only_exposes_language_choice(self):
        settings = (ROOT / 'Host/SettingsView.swift').read_text()
        app = (ROOT / 'Host/MailTradApp.swift').read_text()
        self.assertIn('Picker("Langue cible"', settings)
        for removed in (
            'Traduire automatiquement',
            'Langue source',
            'Préparer les langues',
            'Ouvrir MailTrad à la connexion',
            'Vider le cache',
        ):
            self.assertNotIn(removed, settings)
        self.assertNotIn('Traduction automatique', app)


if __name__ == '__main__':
    unittest.main()
