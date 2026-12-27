#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_PKG_DIR="${ROOT_DIR}/macos"
APP_NAME="Wipa"
BUILD_CONFIG="${1:-release}"
APP_VERSION="$(tr -d '[:space:]' < "${MACOS_PKG_DIR}/VERSION" 2>/dev/null || echo "0.1.0")"
BUILD_NUMBER="${WIPA_BUILD_NUMBER:-$(date +%Y%m%d)01}"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Building ${APP_NAME} v${APP_VERSION} (build ${BUILD_NUMBER}, ${BUILD_CONFIG})..."
if [ ! -f "${ROOT_DIR}/shared/core/target/release/libwipa_core_ffi.a" ]; then
  echo "==> Building shared Rust FFI static library (libwipa_core_ffi.a)..."
  cargo build --manifest-path "${ROOT_DIR}/shared/core/Cargo.toml" -p wipa-core-ffi --release
fi
cp "${ROOT_DIR}/shared/core/crates/wipa-core-ffi/include/wipa_core.h" \
   "${MACOS_PKG_DIR}/Sources/CWipaCore/include/wipa_core.h"
cd "${MACOS_PKG_DIR}"
swift build -c "${BUILD_CONFIG}"

BIN_DIR="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"
if [ ! -f "${BIN_PATH}" ]; then
  echo "Error: Binary not found at ${BIN_PATH}"
  exit 1
fi

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [ -f "${ROOT_DIR}/Assets/macos/AppIcon.icns" ]; then
  cp "${ROOT_DIR}/Assets/macos/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi
if [ -f "${ROOT_DIR}/scripts/openthai_asr_server.py" ]; then
  cp "${ROOT_DIR}/scripts/openthai_asr_server.py" "${RESOURCES_DIR}/openthai_asr_server.py"
fi
for setup_script in setup-openthai-asr.sh setup-local-whisper.sh; do
  if [ -f "${ROOT_DIR}/scripts/${setup_script}" ]; then
    cp "${ROOT_DIR}/scripts/${setup_script}" "${RESOURCES_DIR}/${setup_script}"
    chmod +x "${RESOURCES_DIR}/${setup_script}"
  fi
done
if [ -f "${ROOT_DIR}/shared/core/target/release/wipa-plugin-cli" ]; then
  cp "${ROOT_DIR}/shared/core/target/release/wipa-plugin-cli" "${RESOURCES_DIR}/wipa-plugin-cli"
  chmod +x "${RESOURCES_DIR}/wipa-plugin-cli"
fi
if [ -d "${ROOT_DIR}/shared/plugins" ]; then
  mkdir -p "${RESOURCES_DIR}/Plugins"
  for plugin_dir in "${ROOT_DIR}/shared/plugins"/*; do
    if [ -d "${plugin_dir}" ] && [ -f "${plugin_dir}/manifest.json" ] && [ -f "${plugin_dir}/plugin.wasm" ]; then
      plugin_name="$(basename "${plugin_dir}")"
      mkdir -p "${RESOURCES_DIR}/Plugins/${plugin_name}"
      cp "${plugin_dir}/manifest.json" "${RESOURCES_DIR}/Plugins/${plugin_name}/manifest.json"
      cp "${plugin_dir}/plugin.wasm" "${RESOURCES_DIR}/Plugins/${plugin_name}/plugin.wasm"
    fi
  done
fi
for resource_bundle in "${BIN_DIR}"/*.bundle; do
  if [ -d "${resource_bundle}" ]; then
    cp -R "${resource_bundle}" "${RESOURCES_DIR}/"
  fi
done

# Ensure macOS recognizes both English and Thai localizations for native AppKit menus
mkdir -p "${RESOURCES_DIR}/en.lproj" "${RESOURCES_DIR}/th.lproj"
cat > "${RESOURCES_DIR}/en.lproj/InfoPlist.strings" << 'EOF'
"CFBundleDisplayName" = "Wipa";
"CFBundleName" = "Wipa";
EOF
cat > "${RESOURCES_DIR}/th.lproj/InfoPlist.strings" << 'EOF'
"CFBundleDisplayName" = "Wipa";
"CFBundleName" = "Wipa";
EOF

cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>th</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>Wipa</string>
    <key>CFBundleIdentifier</key>
    <string>com.wipa.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Wipa</string>
    <key>CFBundleDisplayName</key>
    <string>Wipa</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Wipa ต้องการสิทธิ์ไมโครโฟนเพื่อพิมพ์ด้วยเสียง อัดเสียงประชุม และรับคำสั่งเสียงผู้ช่วย AI</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Wipa ต้องการสิทธิ์ Speech Recognition เพื่อถอดเสียงแบบออฟไลน์บนเครื่อง Mac ของคุณ</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Wipa ต้องการสิทธิ์ Screen &amp; System Audio Recording เพื่ออัดเสียงการประชุมจากระบบแบบไร้บอทและเก็บภาพสไลด์ประกอบบันทึก</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Wipa ต้องการสิทธิ์ควบคุมแอปบน macOS (เช่น Reminders, Calendar, Mail) เมื่อคุณสั่งให้ AI Agent ช่วยทำงาน</string>
</dict>
</plist>
EOF

SIGN_IDENTITY="${WIPA_SIGN_IDENTITY:--}"
if [ "${SIGN_IDENTITY}" = "-" ]; then
    echo "==> Signing ${APP_BUNDLE} with ad-hoc signature (com.wipa.macos)..."
    echo "    Tip: set WIPA_SIGN_IDENTITY=\"Your Cert Name\" to preserve macOS TCC permissions across rebuilds."
    codesign --force --deep --sign - --identifier "com.wipa.macos" "${APP_BUNDLE}"
else
    echo "==> Signing ${APP_BUNDLE} with identity '${SIGN_IDENTITY}' (com.wipa.macos)..."
    codesign --force --deep --sign "${SIGN_IDENTITY}" --identifier "com.wipa.macos" "${APP_BUNDLE}"
fi

echo "==> Done! App bundle created at: ${APP_BUNDLE}"
echo "    Launch with: open \"${APP_BUNDLE}\""
