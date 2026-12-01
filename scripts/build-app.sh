#!/usr/bin/env bash
# Build Toolbox.app (Sparkle + Developer ID signing + optional notarization).
# Usage: ./scripts/build-app.sh [--notarize | --no-notarize | --fast] [--allow-adhoc] [path/to/icon.png]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Toolbox"
VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
BUILD_NUMBER="${BUILD_NUMBER:-$VERSION}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="${APP_BUNDLE:-$BUILD_DIR/$APP_NAME.app}"
APP_BUNDLE="${APP_BUNDLE%/}"
NOTARY_PROFILE="${NOTARY_PROFILE:-notary-profile}"

NOTARIZE=2  # 2 = auto (re-notarize if previous build was notarized), 1 = force, 0 = skip
FAST=0
ALLOW_ADHOC=0
ICON_PNG="$ROOT_DIR/assets/AppIcon.png"

for arg in "$@"; do
  case "$arg" in
    --notarize) NOTARIZE=1 ;;
    --no-notarize) NOTARIZE=0 ;;
    --fast) FAST=1; NOTARIZE=0 ;;
    --allow-adhoc) ALLOW_ADHOC=1 ;;
    -h|--help)
      echo "Usage: $0 [--notarize | --no-notarize | --fast] [--allow-adhoc] [icon.png]"
      exit 0
      ;;
    *.png) ICON_PNG="$arg" ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

cd "$ROOT_DIR"

# Resolve signing identity BEFORE touching the existing bundle so a locked/sandboxed Keychain
# can never silently downgrade a Developer ID build to ad-hoc and break macOS TCC permissions.
PREV_TEAM_ID=""
if [[ -d "$APP_BUNDLE" ]]; then
  PREV_TEAM_ID=$(codesign -dv "$APP_BUNDLE" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}' || true)
fi

CERT=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Developer ID Application" | awk -F'"' '{print $2}' || true)
if [[ -z "$CERT" ]]; then
  if [[ "$NOTARIZE" == "1" ]]; then
    echo "error: --notarize requires a 'Developer ID Application' certificate in Keychain" >&2
    exit 1
  elif [[ -n "$PREV_TEAM_ID" && "$PREV_TEAM_ID" != "not set" ]]; then
    echo "error: refusing to overwrite Developer ID-signed bundle ($APP_BUNDLE, TeamIdentifier=$PREV_TEAM_ID) with an ad-hoc build." >&2
    echo "Overwriting a signed bundle with ad-hoc changes the designated requirement and breaks macOS Accessibility/Screen Recording TCC permissions." >&2
    echo "Either run with Keychain access, or build to an isolated path: APP_BUNDLE=.work/Toolbox-dev.app $0 --fast --allow-adhoc" >&2
    exit 1
  elif [[ "$ALLOW_ADHOC" != "1" ]]; then
    echo "error: no 'Developer ID Application' certificate found in Keychain." >&2
    echo "Refusing to silently fall back to ad-hoc signing because changing the designated requirement breaks macOS Accessibility/Screen Recording TCC permissions." >&2
    echo "Unlock your Keychain (or run outside a sandboxed shell), or build to an isolated path with: APP_BUNDLE=.work/Toolbox-dev.app $0 --fast --allow-adhoc" >&2
    exit 1
  fi
fi

if [[ "$NOTARIZE" == "2" ]]; then
  if [[ -d "$APP_BUNDLE" ]] && codesign -v -R="notarized" "$APP_BUNDLE" >/dev/null 2>&1; then
    echo "-> auto-notarize: previous build was notarized"
  else
    NOTARIZE=0
  fi
fi

echo "Building $APP_NAME v$VERSION (build $BUILD_NUMBER)..."

bash "$ROOT_DIR/vendor/fetch-sparkle.sh"

if [[ "$FAST" == "1" ]]; then
  swift build -c debug
  BIN_PATH="$(swift build -c debug --show-bin-path)/$APP_NAME"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

verify_bundle_signature() {
  local bundle="$1"
  local expected_cert="${2:-}"

  if ! codesign --verify --deep --strict "$bundle"; then
    echo "error: code signature verification failed for $bundle" >&2
    return 1
  fi

  local updater="$bundle/Contents/Library/Updater.app"
  if [[ -d "$updater" ]]; then
    if ! codesign --verify --strict "$updater"; then
      echo "error: code signature verification failed for $updater" >&2
      return 1
    fi
  fi

  if [[ -n "$expected_cert" ]]; then
    local expected_team_id=""
    if [[ "$expected_cert" =~ \(([A-Z0-9]{10})\)$ ]]; then
      expected_team_id="${BASH_REMATCH[1]}"
    fi

    local targets=("$bundle")
    if [[ -d "$updater" ]]; then
      targets+=("$updater")
    fi

    local target sig_info team_id
    for target in "${targets[@]}"; do
      sig_info="$(codesign -dv "$target" 2>&1)" || {
        echo "error: failed to inspect code signature for $target" >&2
        return 1
      }
      if echo "$sig_info" | grep -q '^Signature=adhoc$'; then
        echo "error: refusing ad-hoc signature on $target when Developer ID signing was expected ($expected_cert)" >&2
        return 1
      fi
      team_id="$(echo "$sig_info" | awk -F= '/^TeamIdentifier=/{print $2}')"
      if [[ -z "$team_id" || "$team_id" == "not set" ]]; then
        echo "error: missing TeamIdentifier on $target (expected Developer ID: $expected_cert)" >&2
        return 1
      fi
      if [[ -n "$expected_team_id" && "$team_id" != "$expected_team_id" ]]; then
        echo "error: TeamIdentifier mismatch on $target: got '$team_id', expected '$expected_team_id'" >&2
        return 1
      fi
    done
  fi
}

# Assemble, sign, and verify in a dot-prefixed sibling staging directory so:
# 1) Spotlight/LaunchServices ignore the bundle while unsigned, and
# 2) a running Toolbox.app never sees an unsigned binary at $APP_BUNDLE (which
#    otherwise triggers tccd + --check-input-monitoring + Gatekeeper scan
#    write locks and intermittent codesign EIO/EPERM failures).
APP_DIR="$(dirname "$APP_BUNDLE")"
APP_BASE="$(basename "$APP_BUNDLE")"
mkdir -p "$APP_DIR"
STAGING_DIR="$APP_DIR/.${APP_BASE}.staging.$$"
STAGING_BUNDLE="$STAGING_DIR/$APP_BASE"
BACKUP_BUNDLE=""
ICONSET_DIR=""
NOTARIZE_ZIP=""

cleanup() {
  if [[ -n "$BACKUP_BUNDLE" && -e "$BACKUP_BUNDLE" ]]; then
    if [[ ! -e "$APP_BUNDLE" ]]; then
      mv "$BACKUP_BUNDLE" "$APP_BUNDLE" 2>/dev/null || true
    else
      rm -rf "$BACKUP_BUNDLE"
    fi
  fi
  if [[ -n "$STAGING_DIR" && -e "$STAGING_DIR" ]]; then
    rm -rf "$STAGING_DIR"
  fi
  if [[ -n "$ICONSET_DIR" && -e "$ICONSET_DIR" ]]; then
    rm -rf "$ICONSET_DIR"
  fi
  if [[ -n "$NOTARIZE_ZIP" && -e "$NOTARIZE_ZIP" ]]; then
    rm -f "$NOTARIZE_ZIP"
  fi
}
trap cleanup EXIT

rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_BUNDLE/Contents/MacOS" \
         "$STAGING_BUNDLE/Contents/Resources" \
         "$STAGING_BUNDLE/Contents/Frameworks" \
         "$STAGING_BUNDLE/Contents/Library"

cp "$BIN_PATH" "$STAGING_BUNDLE/Contents/MacOS/$APP_NAME"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" \
    "$ROOT_DIR/Resources/Info.plist" > "$STAGING_BUNDLE/Contents/Info.plist"

# Bundle Sparkle framework + Updater helper
cp -R "$ROOT_DIR/vendor/sparkle/Sparkle.framework" "$STAGING_BUNDLE/Contents/Frameworks/"
cp -R "$ROOT_DIR/vendor/sparkle/Sparkle.framework/Versions/Current/Updater.app" "$STAGING_BUNDLE/Contents/Library/"

# Generate AppIcon.icns
if [[ -f "$ICON_PNG" ]]; then
  echo "Generating AppIcon.icns from $ICON_PNG..."
  ICONSET_DIR="$STAGING_DIR/AppIcon.iconset"
  rm -rf "$ICONSET_DIR"
  mkdir -p "$ICONSET_DIR"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_PNG" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
    size2x=$((size * 2))
    sips -z "$size2x" "$size2x" "$ICON_PNG" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET_DIR" -o "$STAGING_BUNDLE/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET_DIR"
  ICONSET_DIR=""
fi

# Code-sign inside-out inside staging before touching $APP_BUNDLE
if [[ -n "$CERT" ]]; then
  echo "Code-signing with: $CERT"
  SIGN_FLAGS=(--force --options=runtime)
  if [[ "$NOTARIZE" != "0" ]]; then
    SIGN_FLAGS+=(--timestamp)
  fi
  codesign --sign "$CERT" "${SIGN_FLAGS[@]}" "$STAGING_BUNDLE/Contents/Library/Updater.app"
  codesign --sign "$CERT" --deep "${SIGN_FLAGS[@]}" "$STAGING_BUNDLE"
else
  echo "Warning: no Developer ID cert found — using ad-hoc signature (--allow-adhoc)"
  if [[ -n "$PREV_TEAM_ID" && "$PREV_TEAM_ID" != "not set" ]]; then
    echo "WARNING: Previous bundle was signed with TeamIdentifier=$PREV_TEAM_ID; ad-hoc signing changes the designated requirement and will break macOS Accessibility/Screen Recording TCC permissions." >&2
  fi
  NOTARIZE=0
  codesign --force --deep -s - "$STAGING_BUNDLE"
fi

verify_bundle_signature "$STAGING_BUNDLE" "$CERT"

# Atomically swap verified bundle into place
if [[ -e "$APP_BUNDLE" ]]; then
  BACKUP_BUNDLE="$APP_DIR/.${APP_BASE}.old.$$"
  mv "$APP_BUNDLE" "$BACKUP_BUNDLE"
fi
mv "$STAGING_BUNDLE" "$APP_BUNDLE"
if [[ -n "$BACKUP_BUNDLE" ]]; then
  rm -rf "$BACKUP_BUNDLE"
  BACKUP_BUNDLE=""
fi
rm -rf "$STAGING_DIR"
STAGING_DIR=""

verify_bundle_signature "$APP_BUNDLE" "$CERT"

if [[ "$NOTARIZE" != "0" ]]; then
  echo "Notarizing + stapling (profile: $NOTARY_PROFILE)..."
  NOTARIZE_ZIP="$BUILD_DIR/notarize.zip"
  rm -f "$NOTARIZE_ZIP"
  ditto -c -k --keepParent "$APP_BUNDLE" "$NOTARIZE_ZIP"
  xcrun notarytool submit "$NOTARIZE_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$NOTARIZE_ZIP"
  NOTARIZE_ZIP=""
  xcrun stapler staple "$APP_BUNDLE"
  codesign -vvvv -R="notarized" "$APP_BUNDLE" >/dev/null
  echo "Built + signed + notarized: $APP_BUNDLE"
else
  echo "Built + signed: $APP_BUNDLE"
fi
