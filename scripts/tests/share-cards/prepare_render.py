"""Build an isolated renderer test app; never mutate the feature checkout."""
import argparse
from pathlib import Path
import plistlib
import re
import shutil

parser = argparse.ArgumentParser()
parser.add_argument('output', type=Path)
parser.add_argument('--demo-config', required=True, type=Path)
args = parser.parse_args()
root = Path(__file__).resolve().parents[3]
out = args.output.resolve()
if out.exists() or root == out or root in out.parents:
    raise SystemExit('Use a fresh output outside the source checkout.')
config = plistlib.loads(args.demo_config.read_bytes())
if not str(config.get('PROJECT_ID', '')).startswith('demo-'):
    raise SystemExit('Renderer QA requires a demo Firebase configuration.')
out.mkdir(parents=True)
for name in ['VerseGarden', 'VerseGardenWidget', 'VerseGarden.xcodeproj']:
    shutil.copytree(root / name, out / name, ignore=shutil.ignore_patterns('xcuserdata'))
shutil.copy2(root / 'VerseGardenInfo.plist', out / 'VerseGardenInfo.plist')
info = plistlib.loads((out / 'VerseGardenInfo.plist').read_bytes())
info.pop('CFBundleURLTypes', None)
info['CFBundleDisplayName'] = 'VG Card Render Tests'
(out / 'VerseGardenInfo.plist').write_bytes(plistlib.dumps(info))
shutil.copy2(args.demo_config, out / 'VerseGarden/GoogleService-Info.plist')
shutil.copy2(Path(__file__).with_name('GardenShareRenderQA.swift'), out / 'VerseGarden/GardenShareRenderQA.swift')
p = out / 'VerseGarden/VerseGardenApp.swift'
s = p.read_text()
anchor = '            AppSceneRootView()'
assert s.count(anchor) == 1
p.write_text(s.replace(anchor, '            GardenShareRenderQAView()', 1))
p = out / 'VerseGarden.xcodeproj/project.pbxproj'
s = re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;', lambda m:
    'PRODUCT_BUNDLE_IDENTIFIER = local.VerseGarden.ShareRenderQA' + ('.Widget' if 'widget' in m.group().lower() else '') + ';', p.read_text())
p.write_text(s)
for relative in ['VerseGarden/Shared/AppGroupKeys.swift', 'VerseGarden/VerseGarden.entitlements', 'VerseGardenWidget/VerseGardenWidgetExtension.entitlements']:
    p = out / relative
    p.write_text(p.read_text().replace('group.com.versegarden.app', 'group.local.VerseGarden.ShareRenderQA'))
print(out)
