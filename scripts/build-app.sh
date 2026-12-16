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

APP_DIR="$(dirname "$APP_BUNDLE")"
APP_BASE="$(basename "$APP_BUNDLE")"
mkdir -p "$APP_DIR"
APP_DIR_CANON="$(cd "$APP_DIR" && pwd)"
APP_BUNDLE_CANON="$APP_DIR_CANON/$APP_BASE"
mkdir -p "$BUILD_DIR"
REAL_BUNDLE_CANON="$(cd "$BUILD_DIR" && pwd)/$APP_NAME.app"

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
  elif [[ "$APP_BUNDLE_CANON" == "$REAL_BUNDLE_CANON" ]]; then
    echo "error: refusing to ad-hoc-sign the real app bundle ($APP_BUNDLE), even with --allow-adhoc." >&2
    echo "Signing $APP_BUNDLE ad-hoc changes the designated requirement and breaks macOS Accessibility/Screen Recording TCC permissions." >&2
    echo "Either unlock Keychain / run outside a sandboxed shell, or build to an isolated path: APP_BUNDLE=.work/Toolbox-dev.app $0 --fast --allow-adhoc" >&2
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

STAGING_DIR="$APP_DIR_CANON/.${APP_BASE}.staging.$$"
STAGING_BUNDLE="$STAGING_DIR/$APP_BASE"
BACKUP_BUNDLE=""
ICONSET_DIR=""
NOTARIZE_ZIP=""
LOCK_DIR="$APP_DIR_CANON/.${APP_BASE}.build.lock"
LOCK_ACQUIRED=0
RECLAIM_LOCK_DIR="${LOCK_DIR}.reclaim"
RECLAIM_LOCK_ACQUIRED=0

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
  if [[ "$RECLAIM_LOCK_ACQUIRED" == "1" && -n "$RECLAIM_LOCK_DIR" ]]; then
    rm -rf "$RECLAIM_LOCK_DIR"
  fi
  if [[ "$LOCK_ACQUIRED" == "1" && -n "$LOCK_DIR" ]]; then
    rm -rf "$LOCK_DIR"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

lock_holder_is_alive() {
  local pid="$1"
  local cmd
  cmd="$(ps -p "$pid" -o command= 2>/dev/null || true)"
  [[ -n "$cmd" && "$cmd" == *"build-app.sh"* ]]
}

# Serialize builds for the same target bundle. Note: --notarize holds this lock
# through xcrun notarytool + stapler staple in staging before swapping $APP_BUNDLE,
# so a concurrent --fast run will wait up to 60s and then time out loudly.
acquire_build_lock() {
  local wait_steps=0
  local max_wait_steps=120  # 60s at 0.5s per poll
  local logged_wait=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    local holder_pid=""
    if [[ -f "$LOCK_DIR/pid" ]]; then
      holder_pid="$(tr -d '[:space:]' < "$LOCK_DIR/pid" 2>/dev/null || true)"
    fi
    if [[ -n "$holder_pid" && "$holder_pid" =~ ^[0-9]+$ ]] && ! lock_holder_is_alive "$holder_pid"; then
      if mkdir "$RECLAIM_LOCK_DIR" 2>/dev/null; then
        RECLAIM_LOCK_ACQUIRED=1
        local current_pid=""
        if [[ -f "$LOCK_DIR/pid" ]]; then
          current_pid="$(tr -d '[:space:]' < "$LOCK_DIR/pid" 2>/dev/null || true)"
        fi
        if [[ "$current_pid" == "$holder_pid" ]]; then
          rm -rf "$LOCK_DIR"
        fi
        rm -rf "$RECLAIM_LOCK_DIR"
        RECLAIM_LOCK_ACQUIRED=0
        continue
      fi
    fi
    if (( wait_steps >= max_wait_steps )); then
      echo "error: timed out waiting for build lock $LOCK_DIR (held by pid ${holder_pid:-unknown})" >&2
      return 1
    fi
    if [[ "$logged_wait" == "0" ]]; then
      echo "Waiting for another build-app.sh (pid ${holder_pid:-unknown}) to finish..." >&2
      logged_wait=1
    fi
    sleep 0.5
    wait_steps=$((wait_steps + 1))
  done
  echo "$$" > "$LOCK_DIR/pid"
  LOCK_ACQUIRED=1
}

acquire_build_lock

echo "Building $APP_NAME v$VERSION (build $BUILD_NUMBER)..."

bash "$ROOT_DIR/vendor/fetch-sparkle.sh"

if [[ "$FAST" == "1" ]]; then
  swift build -c debug
  BIN_PATH="$(swift build -c debug --show-bin-path)/$APP_NAME"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

sign_component() {
  local identity="$1"
  local target="$2"
  shift 2
  if ! codesign --sign "$identity" "$@" "$target"; then
    echo "error: codesign failed for $target (existing $APP_BUNDLE was left untouched)" >&2
    return 1
  fi
}

sign_bundle_inside_out() {
  local bundle="$1"
  local identity="$2"
  shift 2

  local sparkle_ver="$bundle/Contents/Frameworks/Sparkle.framework/Versions/Current"
  if [[ -d "$sparkle_ver/XPCServices" ]]; then
    local xpc
    for xpc in "$sparkle_ver/XPCServices"/*.xpc; do
      [[ -d "$xpc" ]] || continue
      sign_component "$identity" "$xpc" "$@"
    done
  fi
  if [[ -f "$sparkle_ver/Autoupdate" ]]; then
    sign_component "$identity" "$sparkle_ver/Autoupdate" "$@"
  fi
  if [[ -d "$sparkle_ver/Updater.app" ]]; then
    sign_component "$identity" "$sparkle_ver/Updater.app" "$@"
  fi
  if [[ -d "$bundle/Contents/Frameworks/Sparkle.framework" ]]; then
    sign_component "$identity" "$bundle/Contents/Frameworks/Sparkle.framework" "$@"
  fi
  if [[ -d "$bundle/Contents/Library/Updater.app" ]]; then
    sign_component "$identity" "$bundle/Contents/Library/Updater.app" "$@"
  fi
  sign_component "$identity" "$bundle" "$@"
}

verify_bundle_signature() {
  local bundle="$1"
  local expected_cert="${2:-}"

  if ! codesign --verify --deep --strict "$bundle"; then
    echo "error: code signature verification failed for $bundle" >&2
    return 1
  fi

  local targets=("$bundle")
  local nested_candidates=(
    "$bundle/Contents/Library/Updater.app"
    "$bundle/Contents/Frameworks/Sparkle.framework"
    "$bundle/Contents/Frameworks/Sparkle.framework/Versions/Current/Updater.app"
    "$bundle/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate"
  )
  local sparkle_xpc_dir="$bundle/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices"
  if [[ -d "$sparkle_xpc_dir" ]]; then
    local xpc
    for xpc in "$sparkle_xpc_dir"/*.xpc; do
      [[ -d "$xpc" ]] || continue
      nested_candidates+=("$xpc")
    done
  fi

  local candidate
  for candidate in "${nested_candidates[@]}"; do
    if [[ -e "$candidate" ]]; then
      if ! codesign --verify --strict "$candidate"; then
        echo "error: code signature verification failed for $candidate" >&2
        return 1
      fi
      targets+=("$candidate")
    fi
  done

  if [[ -n "$expected_cert" ]]; then
    local expected_team_id=""
    if [[ "$expected_cert" =~ \(([A-Z0-9]{10})\)$ ]]; then
      expected_team_id="${BASH_REMATCH[1]}"
    fi

    local target sig_info team_id
    for target in "${targets[@]}"; do
      sig_info="$(codesign -dvv "$target" 2>&1)" || {
        echo "error: failed to inspect code signature for $target" >&2
        return 1
      }
      if printf '%s\n' "$sig_info" | grep -q '^Signature=adhoc$'; then
        echo "error: refusing ad-hoc signature on $target when Developer ID signing was expected ($expected_cert)" >&2
        return 1
      fi
      team_id="$(printf '%s\n' "$sig_info" | awk -F= '/^TeamIdentifier=/{print $2}')"
      if [[ -z "$team_id" || "$team_id" == "not set" ]]; then
        echo "error: missing TeamIdentifier on $target (expected Developer ID: $expected_cert)" >&2
        return 1
      fi
      if [[ -n "$expected_team_id" && "$team_id" != "$expected_team_id" ]]; then
        echo "error: TeamIdentifier mismatch on $target: got '$team_id', expected '$expected_team_id'" >&2
        return 1
      fi
      if ! printf '%s\n' "$sig_info" | grep -Fqx "Authority=$expected_cert"; then
        echo "error: signing authority mismatch on $target (expected '$expected_cert')" >&2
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

# Generate AppIcon.icns (cached by SHA-256 of $ICON_PNG)
if [[ -f "$ICON_PNG" ]]; then
  ICON_HASH="$(shasum -a 256 "$ICON_PNG" | awk '{print $1}')"
  ICON_CACHE_DIR="$BUILD_DIR/.cache"
  CACHED_ICNS="$ICON_CACHE_DIR/AppIcon.icns"
  CACHED_HASH_FILE="$ICON_CACHE_DIR/AppIcon.sha256"
  if [[ -f "$CACHED_ICNS" && -f "$CACHED_HASH_FILE" ]] && [[ "$(cat "$CACHED_HASH_FILE" 2>/dev/null || true)" == "$ICON_HASH" ]]; then
    cp "$CACHED_ICNS" "$STAGING_BUNDLE/Contents/Resources/AppIcon.icns"
  else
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
    mkdir -p "$ICON_CACHE_DIR"
    cp "$STAGING_BUNDLE/Contents/Resources/AppIcon.icns" "$CACHED_ICNS.tmp.$$"
    mv "$CACHED_ICNS.tmp.$$" "$CACHED_ICNS"
    printf '%s\n' "$ICON_HASH" > "$CACHED_HASH_FILE.tmp.$$"
    mv "$CACHED_HASH_FILE.tmp.$$" "$CACHED_HASH_FILE"
  fi
fi

# DMG window background. It ships inside the (signed) app so the DMG needs no hidden
# .background folder, which Finder shows when "show hidden files" is on. The Fastfile's
# make_dmg points the Finder layout at this file and refuses to build a DMG without it.
if command -v node >/dev/null 2>&1; then
  node "$ROOT_DIR/scripts/make-dmg-bg.mjs" "$STAGING_BUNDLE/Contents/Resources/dmg-background.png" >/dev/null
else
  echo "warning: node not found; skipping dmg-background.png (fastlane DMG builds need it)" >&2
fi

# Strip extended-attribute detritus that can break codesign
xattr -dr com.apple.quarantine "$STAGING_BUNDLE" 2>/dev/null || true
xattr -dr com.apple.FinderInfo "$STAGING_BUNDLE" 2>/dev/null || true
xattr -dr com.apple.ResourceFork "$STAGING_BUNDLE" 2>/dev/null || true
if xattr -lr "$STAGING_BUNDLE" 2>/dev/null | grep -Eq 'com\.apple\.(quarantine|FinderInfo|ResourceFork)'; then
  echo "Warning: extended-attribute detritus remained after stripping in $STAGING_BUNDLE" >&2
fi

# Code-sign explicitly inside-out inside staging before touching $APP_BUNDLE
if [[ -n "$CERT" ]]; then
  echo "Code-signing with: $CERT"
  SIGN_FLAGS=(--force --options=runtime)
  if [[ "$NOTARIZE" != "0" ]]; then
    SIGN_FLAGS+=(--timestamp)
  fi
  sign_bundle_inside_out "$STAGING_BUNDLE" "$CERT" "${SIGN_FLAGS[@]}"
else
  echo "Warning: no Developer ID cert found — using ad-hoc signature (--allow-adhoc)"
  if [[ -n "$PREV_TEAM_ID" && "$PREV_TEAM_ID" != "not set" ]]; then
    echo "WARNING: Previous bundle was signed with TeamIdentifier=$PREV_TEAM_ID; ad-hoc signing changes the designated requirement and will break macOS Accessibility/Screen Recording TCC permissions." >&2
  fi
  NOTARIZE=0
  sign_bundle_inside_out "$STAGING_BUNDLE" "-" --force
fi

verify_bundle_signature "$STAGING_BUNDLE" "$CERT"

if [[ "$NOTARIZE" != "0" ]]; then
  echo "Notarizing + stapling (profile: $NOTARY_PROFILE)..."
  NOTARIZE_ZIP="$STAGING_DIR/notarize.zip"
  rm -f "$NOTARIZE_ZIP"
  ditto -c -k --keepParent "$STAGING_BUNDLE" "$NOTARIZE_ZIP"
  xcrun notarytool submit "$NOTARIZE_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$NOTARIZE_ZIP"
  NOTARIZE_ZIP=""
  xcrun stapler staple "$STAGING_BUNDLE"
  xcrun stapler validate "$STAGING_BUNDLE" >/dev/null
  verify_bundle_signature "$STAGING_BUNDLE" "$CERT"
  codesign -vvvv -R="notarized" "$STAGING_BUNDLE" >/dev/null
fi

# Atomically swap verified (and notarized+stapled, if requested) bundle into place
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
  xcrun stapler validate "$APP_BUNDLE" >/dev/null
  codesign -vvvv -R="notarized" "$APP_BUNDLE" >/dev/null
  echo "Built + signed + notarized: $APP_BUNDLE"
else
  echo "Built + signed: $APP_BUNDLE"
fi

if [[ "$APP_BUNDLE_CANON" == "$REAL_BUNDLE_CANON" ]] && pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  echo "Note: $APP_NAME is currently running from the previous bundle. Restart to use this build: pkill -x $APP_NAME; open \"$APP_BUNDLE\""
fi
