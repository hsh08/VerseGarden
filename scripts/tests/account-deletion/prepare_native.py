"""Copy sources for a demo-only native SDK harness; never edit the real project."""
import argparse
from pathlib import Path
import plistlib
import re
import shutil

parser = argparse.ArgumentParser()
parser.add_argument('output', type=Path)
args = parser.parse_args()
root = Path(__file__).resolve().parents[3]
out = args.output.resolve()
if out.exists():
    raise SystemExit('Use a fresh QA directory; existing files are never overwritten.')
if root == out or root in out.parents:
    raise SystemExit('QA output must be outside the source checkout.')
out.mkdir(parents=True)
for name in ['VerseGarden', 'VerseGardenWidget', 'VerseGarden.xcodeproj']:
    shutil.copytree(root / name, out / name, ignore=shutil.ignore_patterns('xcuserdata'))
shutil.copy2(root / 'VerseGardenInfo.plist', out / 'VerseGardenInfo.plist')
shutil.copy2(root / 'scripts/tests/account-deletion/NativeQA.swift', out / 'VerseGarden/AccountDeletionNativeQA.swift')
p = out / 'VerseGarden/VerseGardenApp.swift'
s = p.read_text()
anchor = '            AppSceneRootView()'
assert s.count(anchor) == 1
p.write_text(s.replace(anchor, '''            if ProcessInfo.processInfo.environment["VG_DELETION_QA_STAGE"] != nil {
                AccountDeletionNativeQAView()
            } else { AppSceneRootView() }''', 1))
p = out / 'VerseGarden/Shared/AppGroupKeys.swift'
p.write_text(p.read_text().replace('group.com.versegarden.app', 'group.local.VerseGarden.AccountDeletionPhase2QA'))
p = out / 'VerseGarden.xcodeproj/project.pbxproj'
s = re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;', lambda m:
           'PRODUCT_BUNDLE_IDENTIFIER = local.VerseGarden.AccountDeletionPhase2QA' +
           ('.Widget' if 'widget' in m.group().lower() else '') + ';', p.read_text())
assert s.count('PRODUCT_BUNDLE_IDENTIFIER = local.VerseGarden.AccountDeletionPhase2QA.Widget;') == 2
p.write_text(s)
(out / 'qa.entitlements').write_bytes(plistlib.dumps({
    'application-identifier': 'QQYT9MQYWN.local.VerseGarden.AccountDeletionPhase2QA',
    'com.apple.developer.team-identifier': 'QQYT9MQYWN',
    'keychain-access-groups': ['QQYT9MQYWN.local.VerseGarden.AccountDeletionPhase2QA'],
    'com.apple.security.application-groups': ['group.local.VerseGarden.AccountDeletionPhase2QA']
}))
print(out)
