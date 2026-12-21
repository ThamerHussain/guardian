#!/usr/bin/env bash
# build.sh — compiles Guardian.app from sources using swiftc.
# Run from the Guardian/ directory or pass the path as $1.
#
# Usage:
#   ./build.sh                 # builds build/Guardian.app
#   ./build.sh --open          # ...and opens it
#   ./build.sh --install       # ...and copies it to /Applications
#   ./build.sh --dmg           # ...and packs build/Guardian.dmg

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/Sources"
RES="$SCRIPT_DIR/Resources"
BUILD="$SCRIPT_DIR/build"
APP="$BUILD/Guardian.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"

# ── macOS SDK ────────────────────────────────────────────────────────────────
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
if [[ -z "$SDK" ]]; then
  echo "❌  Xcode Command Line Tools not found. Install with: xcode-select --install"
  exit 1
fi
MACOS_VER="$(sw_vers -productVersion | cut -d. -f1-2)"
echo "▶  Building for macOS $MACOS_VER (SDK: $SDK)"

# ── Create .app bundle skeleton ──────────────────────────────────────────────
rm -rf "$APP"
mkdir -p "$MACOS" "$CONTENTS/Resources"

# ── Compile ──────────────────────────────────────────────────────────────────
SWIFT_SOURCES=(
  "$SRC/Shortcut.swift"
  "$SRC/GuardState.swift"
  "$SRC/AuditPlan.swift"
  "$SRC/AppSettings.swift"
  "$SRC/AppInfo.swift"
  "$SRC/Access.swift"
  "$SRC/LoginItem.swift"
  "$SRC/GlobalHotKey.swift"
  "$SRC/InputBlocker.swift"
  "$SRC/UnlockAuthenticator.swift"
  "$SRC/KeepAwake.swift"
  "$SRC/AuditRecorder.swift"
  "$SRC/LockController.swift"
  "$SRC/Theme.swift"
  "$SRC/MenuBarIcon.swift"
  "$SRC/StatusMenu.swift"
  "$SRC/SettingsModel.swift"
  "$SRC/AuditOptionsView.swift"
  "$SRC/SettingsWindowController.swift"
  "$SRC/AppController.swift"
  "$SRC/main.swift"
)
echo "▶  Compiling Swift sources…"
SHIELD_OBJ="$BUILD/ExceptionShield.o"
clang -fobjc-arc -O2 -c "$SRC/ExceptionShield.m" \
  -isysroot "$SDK" -target "arm64-apple-macos${MACOS_VER}" \
  -o "$SHIELD_OBJ"
swiftc \
  -import-objc-header "$SRC/ExceptionShield.h" \
  -sdk "$SDK" \
  -target "arm64-apple-macos${MACOS_VER}" \
  -O \
  -module-name Guardian \
  -framework AppKit \
  -framework Carbon \
  -framework ApplicationServices \
  -framework SwiftUI \
  -framework ServiceManagement \
  -framework LocalAuthentication \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework CoreImage \
  "${SWIFT_SOURCES[@]}" \
  "$SHIELD_OBJ" \
  -o "$MACOS/Guardian"
rm -f "$SHIELD_OBJ"

echo "▶  Copying resources…"
cp "$RES/Info.plist" "$CONTENTS/Info.plist"

plutil -replace CFBundleShortVersionString -string "${APP_VERSION:-1.1.3}" "$CONTENTS/Info.plist"

if [[ -f "$RES/AppIcon.icns" ]]; then
  cp "$RES/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
fi
if [[ -f "$RES/AppIcon.png" ]]; then
  cp "$RES/AppIcon.png" "$CONTENTS/Resources/AppIcon.png"
fi
# ── Sign ──────────────────────────────────────────────────────────────────────
# Default: ad-hoc. macOS then forgets the Accessibility / Input Monitoring approvals after
# every rebuild. To keep them, sign with your own certificate: put its name or hash in a file
# called .signing-identity next to this script (it is git-ignored) or export GUARDIAN_SIGN_IDENTITY.
# GUARDIAN_ADHOC=1 forces an ad-hoc build that carries no certificate name (use it for anything you share).
# List yours with:  security find-identity -v -p codesigning
IDENTITY="${GUARDIAN_SIGN_IDENTITY:-}"
if [[ -n "${GUARDIAN_ADHOC:-}" ]]; then
  IDENTITY=""          # force an ad-hoc build (used for installers you want to share)
elif [[ -z "$IDENTITY" && -f "$SCRIPT_DIR/.signing-identity" ]]; then
  IDENTITY="$(head -n1 "$SCRIPT_DIR/.signing-identity" | tr -d '[:space:]')"
fi
if [[ -n "$IDENTITY" ]]; then
  echo "▶  Signing with your local certificate (approvals survive rebuilds)…"
  codesign --force --sign "$IDENTITY" \
    --identifier "local.guardian.app" \
    "$APP"
else
  echo "▶  Ad-hoc signing (approvals reset on every rebuild; see .signing-identity in README)…"
  codesign --force --sign - \
    --identifier "local.guardian.app" \
    --requirements '=designated => identifier "local.guardian.app"' \
    "$APP"
fi

echo ""
echo "✅  Built: $APP"
echo ""
echo "To launch:"
echo "  open '$APP'"
echo ""
echo "First launch: macOS will ask for Accessibility and Input Monitoring."
echo "Grant both in System Settings → Privacy & Security."

# ── Optional flags ──────────────────────────────────────────────────────────
for arg in "$@"; do
  case "$arg" in
    --install)
      TARGET_DIR="/Applications"
      if ! cp -R "$APP" "$TARGET_DIR/Guardian.app" 2>/dev/null; then
        TARGET_DIR="$HOME/Applications"
        mkdir -p "$TARGET_DIR"
        cp -R "$APP" "$TARGET_DIR/Guardian.app"
      fi
      echo "▶  Installed to: $TARGET_DIR/Guardian.app"
      echo "   You can now launch it anytime from Spotlight (⌘ + Space) or Finder!"
      open "$TARGET_DIR/Guardian.app"
      ;;
    --dmg)
      bash "$SCRIPT_DIR/scripts/create_dmg.sh"
      ;;
    --open)
      echo "▶  Opening app…"
      open "$APP"
      ;;
  esac
done
