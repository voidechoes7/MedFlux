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
runner=root/'windows/runner/main.cpp'
source=runner.read_text().replace('L"qynx_qbank"','L"QYNX QBank"')
sizing = """RECT workArea = {0, 0, 1280, 800};
  ::SystemParametersInfo(SPI_GETWORKAREA, 0, &workArea, 0);
  const UINT dpi = ::GetDpiForSystem();
  const double scale = dpi > 0 ? dpi / 96.0 : 1.0;
  const double availableWidth = (workArea.right - workArea.left) / scale - 32;
  const double availableHeight = (workArea.bottom - workArea.top) / scale - 64;
  const unsigned int clientWidth = static_cast<unsigned int>(availableWidth > 1280 ? 1280 : availableWidth > 320 ? availableWidth : 320);
  const unsigned int clientHeight = static_cast<unsigned int>(availableHeight > 800 ? 800 : availableHeight > 360 ? availableHeight : 360);
  Win32Window::Size size(clientWidth, clientHeight);"""
source,count=re.subn(r'Win32Window::Size size\(\d+,\s*\d+\);',sizing,source)
assert count==1,'Unknown Windows initial-size template'
runner.write_text(source)
print('Prepared stable Windows QYNXQBank identity; Auth credentials remain in OS secure storage.')
# Apply to the actual top-level HWND before the Flutter view is made visible.
# WDA_EXCLUDEFROMCAPTURE is supported from Windows 10 version 2004; older
# supported Windows versions render protected content black (WDA_MONITOR).
window=root/'windows/runner/flutter_window.cpp'
source=window.read_text()
pattern=r'(bool FlutterWindow::OnCreate\(\)\s*\{\s*if \(!Win32Window::OnCreate\(\)\)\s*\{\s*return false;\s*\})'
protection='''

  // QYNX_CAPTURE_PROTECTION: no unprotected top-level study window.
  constexpr DWORD kExcludeFromCapture = 0x00000011;
  if (!::SetWindowDisplayAffinity(GetHandle(), kExcludeFromCapture)) {
    return false;
  }
  DWORD affinity = 0;
  if (!::GetWindowDisplayAffinity(GetHandle(), &affinity) ||
      (affinity != kExcludeFromCapture && affinity != WDA_MONITOR)) {
    return false;
  }
'''
if 'QYNX_CAPTURE_PROTECTION' not in source:
 source,count=re.subn(pattern,lambda m:m[1]+protection,source)
 assert count==1,'Unknown Flutter window template: capture protection was not installed'
 window.write_text(source)
print('Windows capture exclusion installed and verified during native window creation.')
