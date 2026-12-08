#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SuperDock"
FINAL_APP_BUNDLE="/Applications/${APP_NAME}.app"
MAS_BUILD="${MAS_BUILD:-false}"
if [[ "${1:-}" == "--mas" ]]; then
    MAS_BUILD=true
fi
BUILD_TMP="$(mktemp -d "${TMPDIR:-/tmp}/multiscreendock_build.XXXXXX")"
trap 'rm -rf "${BUILD_TMP}"' EXIT

APP_BUNDLE="${BUILD_TMP}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

echo "1/3 Generating parametric SuperDock icon..."
ICONSET_DIR="${BUILD_TMP}/AppIcon.iconset"
mkdir -p "${ICONSET_DIR}"
ICON_THEME="${ICON_THEME:-amber}"
swift "${PROJECT_DIR}/scripts/generate_icon.swift" "${ICONSET_DIR}" "${ICON_THEME}"
iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"

echo "2/3 Creating Info.plist..."
cat > "${CONTENTS_DIR}/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>es</string>
        <string>fr</string>
        <string>de</string>
        <string>pt</string>
        <string>it</string>
        <string>ja</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>SuperDock</string>
    <key>CFBundleExecutable</key>
    <string>SuperDock</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.romainsamson.SuperDock</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SuperDock</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>ITSAppUsesNonExemptEncryption</key>
    <false/>
EOF
if [[ "${MAS_BUILD}" != "true" ]]; then
cat >> "${CONTENTS_DIR}/Info.plist" << 'EOF'
    <key>NSAppleEventsUsageDescription</key>
    <string>SuperDock utilise System Events pour ouvrir les fenêtres du Finder, vider la corbeille ou masquer automatiquement le Dock natif d'Apple.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>SuperDock capture des miniatures locales de vos fenêtres ouvertes pour afficher des aperçus en direct au survol du Dock.</string>
EOF
fi
cat >> "${CONTENTS_DIR}/Info.plist" << 'EOF'
</dict>
</plist>
EOF

echo "3/3 Compiling native Apple Silicon binary (arm64)..."
SOURCES=(
    "${PROJECT_DIR}/Sources/L10n.swift"
    "${PROJECT_DIR}/Sources/Settings.swift"
    "${PROJECT_DIR}/Sources/UpdateChecker.swift"
    "${PROJECT_DIR}/Sources/Models.swift"
    "${PROJECT_DIR}/Sources/FolderStackPanel.swift"
    "${PROJECT_DIR}/Sources/WindowPreviewController.swift"
    "${PROJECT_DIR}/Sources/CursorPortalController.swift"
    "${PROJECT_DIR}/Sources/WindowSnapperController.swift"
    "${PROJECT_DIR}/Sources/ExternalDisplayDDCController.swift"
    "${PROJECT_DIR}/Sources/SuperDockPreferencesView.swift"
    "${PROJECT_DIR}/Sources/DockPanelView.swift"
    "${PROJECT_DIR}/Sources/SecondaryMenuBarAndPreferences.swift"
    "${PROJECT_DIR}/Sources/MultiScreenController.swift"
    "${PROJECT_DIR}/Sources/AppDelegate.swift"
    "${PROJECT_DIR}/Sources/main.swift"
)

FRAMEWORKS=(-framework Cocoa -framework SwiftUI -framework QuartzCore -framework ColorSync -framework ServiceManagement -framework QuickLookThumbnailing -framework ApplicationServices -framework ScreenCaptureKit -framework Carbon -framework CoreAudio -framework IOKit)
SWIFT_FLAGS=()
if [[ "${MAS_BUILD}" == "true" ]]; then
    echo "   (Mac App Store build mode: -DAPP_STORE + App Sandbox entitlements)"
    SWIFT_FLAGS+=(-DAPP_STORE)
fi

swiftc -O "${SWIFT_FLAGS[@]}" -target arm64-apple-macos14.0 "${FRAMEWORKS[@]}" "${SOURCES[@]}" -o "${MACOS_DIR}/${APP_NAME}"

if [[ -z "${CODESIGN_IDENTITY:-}" ]]; then
    DEV_CERT="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 'Apple Development:' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
    CODESIGN_IDENTITY="${DEV_CERT:--}"
fi
if [[ "${MAS_BUILD}" == "true" ]]; then
    PROVISION_PROFILE="${PROJECT_DIR}/packaging/mas/embedded.provisionprofile"
    if [[ -f "${PROVISION_PROFILE}" ]]; then
        cp "${PROVISION_PROFILE}" "${CONTENTS_DIR}/embedded.provisionprofile"
    fi
    xattr -cr "${APP_BUNDLE}"
    ENTITLEMENTS_PATH="${PROJECT_DIR}/packaging/mas/MultiScreenDock-MAS.entitlements"
    codesign --force --deep --entitlements "${ENTITLEMENTS_PATH}" --sign "${CODESIGN_IDENTITY}" "${APP_BUNDLE}"
    codesign --verify --deep --strict "${APP_BUNDLE}"
else
    xattr -cr "${APP_BUNDLE}"
    codesign --force --deep --sign "${CODESIGN_IDENTITY}" "${APP_BUNDLE}"
fi

if [[ "${MAS_BUILD}" == "true" && -n "${MAS_INSTALLER_IDENTITY:-}" ]]; then
    PKG_PATH="${PROJECT_DIR}/${APP_NAME}-MAS.pkg"
    rm -f "${PKG_PATH}"
    productbuild --component "${APP_BUNDLE}" /Applications --sign "${MAS_INSTALLER_IDENTITY}" "${PKG_PATH}"
    echo "Mac App Store package ready: ${PKG_PATH}"
fi

rm -rf "${FINAL_APP_BUNDLE}"
ditto --norsrc "${APP_BUNDLE}" "${FINAL_APP_BUNDLE}"
xattr -cr "${FINAL_APP_BUNDLE}"

echo "Build complete: ${FINAL_APP_BUNDLE}"
