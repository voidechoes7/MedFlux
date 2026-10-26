"""Set the stable Windows product name and icon; never add server credentials."""
from pathlib import Path
from PIL import Image
import re
root=Path(__file__).resolve().parents[1]
cmake=root/'windows/CMakeLists.txt'
source=cmake.read_text();source,count=re.subn(r'set\(BINARY_NAME "[^"]+"\)','set(BINARY_NAME "QYNXQBank")',source)
assert count==1,'Unknown Windows template';cmake.write_text(source)
resource=root/'windows/runner/Runner.rc';source=resource.read_text()
source=re.sub(r'VALUE "CompanyName", "[^"]+"','VALUE "CompanyName", "QYNX"',source)
source=re.sub(r'VALUE "FileDescription", "[^"]+"','VALUE "FileDescription", "QYNX QBank"',source)
source=re.sub(r'VALUE "ProductName", "[^"]+"','VALUE "ProductName", "QYNX QBank"',source)
source=re.sub(r'VALUE "InternalName", "[^"]+"','VALUE "InternalName", "QYNXQBank"',source)
source=re.sub(r'VALUE "OriginalFilename", "[^"]+"','VALUE "OriginalFilename", "QYNXQBank.exe"',source)
resource.write_text(source)
icon=Image.open(root/'assets/branding/qynx_logo.jpg').convert('RGBA').resize((256,256))
icon.save(root/'windows/runner/resources/app_icon.ico',sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])
runner=root/'windows/runner/main.cpp';source=runner.read_text().replace('L"qynx_qbank"','L"QYNX QBank"');runner.write_text(source)
print('Prepared stable Windows QYNXQBank identity; Auth credentials remain in OS secure storage.')
