"""Configure Flutter's generated Android project; never create a signing key."""
import json
import re
import shutil
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
identity = json.loads((root / 'android-release.json').read_text())
package = identity['applicationId']
assert re.fullmatch(r'[a-z][a-z0-9]*(\.[a-z][a-z0-9]*){2,}', package)
app = root / 'android/app'
gradle = app / 'build.gradle.kts'
source = gradle.read_text()
for field in ('namespace', 'applicationId'):
    source, count = re.subn(rf'{field}\s*=\s*"[^"]+"', f'{field} = "{package}"', source)
    assert count == 1, f'Unexpected {field} in Flutter template'
source, count = re.subn(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
                        'signingConfig = null // Sign only outside CI with the permanent key.', source)
assert count == 1, 'Refusing an unknown or pre-signed release configuration'
gradle.write_text(source)
shutil.rmtree(app / 'src/main/kotlin', ignore_errors=True)
activity = app / 'src/main/kotlin' / package.replace('.', '/') / 'MainActivity.kt'
activity.parent.mkdir(parents=True)
secure = '' if identity['allowScreenshots'] else '''
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }
'''
activity.write_text((root/'tools/android_recovery_bridge.kt').read_text()
                    .replace('__PACKAGE__', package).replace('__SECURE_ON_CREATE__', secure))
android = '{http://schemas.android.com/apk/res/android}'
manifest = app / 'src/main/AndroidManifest.xml'
tree = ET.parse(manifest)
node = tree.getroot()
if not any(p.get(android + 'name') == 'android.permission.INTERNET' for p in node.findall('uses-permission')):
    node.insert(0, ET.Element('uses-permission', {android + 'name': 'android.permission.INTERNET'}))
node.insert(0, ET.Element('uses-permission', {android + 'name': 'android.permission.USE_BIOMETRIC'}))
application = node.find('application')
application.set(android + 'allowBackup', 'false')
application.set(android + 'fullBackupContent', 'false')
application.set(android + 'dataExtractionRules', '@xml/data_extraction_rules')
application.set(android + 'networkSecurityConfig', '@xml/network_security_config')
application.set(android + 'usesCleartextTraffic', 'false')
application.set(android + 'label', identity['label'])
application.set(android + 'icon', '@mipmap/qynx_icon')
application.set(android + 'roundIcon', '@mipmap/qynx_icon')
ET.register_namespace('android', 'http://schemas.android.com/apk/res/android')
tree.write(manifest, encoding='unicode', xml_declaration=True)
xml_dir = app / 'src/main/res/xml'
xml_dir.mkdir(parents=True, exist_ok=True)
(xml_dir / 'data_extraction_rules.xml').write_text('''<?xml version="1.0" encoding="utf-8"?>
<data-extraction-rules>
  <cloud-backup>
    <exclude domain="root" path="." />
    <exclude domain="file" path="." />
    <exclude domain="database" path="." />
    <exclude domain="sharedpref" path="." />
    <exclude domain="external" path="." />
  </cloud-backup>
  <device-transfer>
    <exclude domain="root" path="." />
    <exclude domain="file" path="." />
    <exclude domain="database" path="." />
    <exclude domain="sharedpref" path="." />
    <exclude domain="external" path="." />
  </device-transfer>
</data-extraction-rules>
''')
(xml_dir / 'network_security_config.xml').write_text('''<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
  <base-config cleartextTrafficPermitted="false">
    <trust-anchors>
      <certificates src="system" />
    </trust-anchors>
  </base-config>
</network-security-config>
''')
drawable = app / 'src/main/res/drawable'
drawable.mkdir(parents=True, exist_ok=True)
shutil.copyfile(root / 'assets/branding/medflux_icon.jpg', drawable / 'medflux_icon.jpg')
# A true adaptive icon fills the launcher mask with black, without a white inset.
legacy=app/'src/main/res/mipmap-anydpi';legacy.mkdir(parents=True,exist_ok=True)
adaptive=app/'src/main/res/mipmap-anydpi-v26';adaptive.mkdir(parents=True,exist_ok=True)
(legacy/'qynx_icon.xml').write_text('''<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
<item><shape><solid android:color="#000000"/></shape></item>
<item><bitmap android:src="@drawable/medflux_icon" android:gravity="fill" android:filter="true"/></item>
</layer-list>''')
(drawable/'qynx_icon_foreground.xml').write_text('''<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
<item android:left="14dp" android:top="14dp" android:right="14dp" android:bottom="14dp"><bitmap android:src="@drawable/medflux_icon" android:gravity="fill" android:filter="true"/></item>
</layer-list>''')
(adaptive/'qynx_icon.xml').write_text('''<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
<background android:drawable="@android:color/black"/>
<foreground android:drawable="@drawable/qynx_icon_foreground"/>
</adaptive-icon>''')
print(f'Prepared unsigned release for {package}; screenshots={identity["allowScreenshots"]}')

# BiometricPrompt requires an AppCompat theme on supported Android devices.
for style_file in (app / 'src/main/res').glob('values*/styles.xml'):
    text = style_file.read_text().replace('parent="@android:style/Theme.Light.NoTitleBar"', 'parent="Theme.AppCompat.DayNight.NoActionBar"').replace('parent="@android:style/Theme.Black.NoTitleBar"', 'parent="Theme.AppCompat.DayNight.NoActionBar"')
    style_file.write_text(text)
