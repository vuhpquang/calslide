#!/usr/bin/env bash
# build.sh — builds CalSlide.app (universal), signs it and packs build/CalSlide.dmg.
#
#   ./build.sh                     # signed with "CalSlide Self-Signed" if it is in the keychain, else ad-hoc
#   TEAM_ID="<identity>" ./build.sh
#
# Why a self-signed identity: the Calendars permission (TCC) and the in-app updater both pin the
# designated requirement, which stays stable only with the same certificate across builds.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="CalSlide"
BUILD_DIR="$(pwd)/build"
APP_PATH="${BUILD_DIR}/${APP_NAME}.app"
DMG_PATH="${BUILD_DIR}/${APP_NAME}.dmg"
SELF_SIGNED_IDENTITY="CalSlide Self-Signed"
if [[ -z "${TEAM_ID:-}" ]]; then
    if security find-identity -p codesigning 2>/dev/null | grep -q "\"${SELF_SIGNED_IDENTITY}\""; then
        TEAM_ID="${SELF_SIGNED_IDENTITY}"
    else
        TEAM_ID="-"
    fi
fi

echo "==> Preparing build directory…"
git submodule update --init --recursive
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

echo "==> Building universal release binary (arm64 + x86_64)…"
swift build -c release --arch arm64 --arch x86_64
BINARY_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
[[ -f "${BINARY_PATH}" ]] || { echo "ERROR: binary not found at ${BINARY_PATH}" >&2; exit 1; }

echo "==> Assembling ${APP_NAME}.app…"
mkdir -p "${APP_PATH}/Contents/MacOS" "${APP_PATH}/Contents/Resources"
cp "${BINARY_PATH}" "${APP_PATH}/Contents/MacOS/${APP_NAME}"
cp "Sources/CalSlide/Resources/Info.plist" "${APP_PATH}/Contents/Info.plist"

ICON_SRC="Sources/CalSlide/Resources/AppIcon.png"   # regenerate with: swift scripts/make-icon.swift
if [[ -f "${ICON_SRC}" ]]; then
    echo "==> Building AppIcon.icns…"
    ICONSET="${BUILD_DIR}/AppIcon.iconset"
    mkdir -p "${ICONSET}"
    for s in 16 32 128 256 512; do
        sips -z $s $s             "${ICON_SRC}" --out "${ICONSET}/icon_${s}x${s}.png"    >/dev/null
        sips -z $((s*2)) $((s*2)) "${ICON_SRC}" --out "${ICONSET}/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "${ICONSET}" -o "${APP_PATH}/Contents/Resources/AppIcon.icns"
    rm -rf "${ICONSET}"
fi

echo "==> Code-signing with: ${TEAM_ID}"
codesign --deep --force --sign "${TEAM_ID}" "${APP_PATH}"
codesign --verify --deep --strict "${APP_PATH}"
echo "==> Signature OK."

echo "==> Creating DMG…"
STAGING="${BUILD_DIR}/dmg_staging"
mkdir -p "${STAGING}"
cp -R "${APP_PATH}" "${STAGING}/"
ln -s /Applications "${STAGING}/Applications"
hdiutil create -volname "${APP_NAME}" -srcfolder "${STAGING}" -fs HFS+ -format UDZO -ov "${DMG_PATH}" >/dev/null
rm -rf "${STAGING}"
echo "==> Done → ${DMG_PATH}"
