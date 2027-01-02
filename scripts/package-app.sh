#!/usr/bin/env bash
#
# Builds Reticle.app from the Swift package, with App Intents metadata.
#
# `swift build` produces a bare executable and no App Intents metadata — the
# Metadata.appintents bundle that Shortcuts, Spotlight and Siri read to discover
# an app's actions.  Xcode generates it in a build phase; outside Xcode we have
# to run the same toolchain tools ourselves, which is what this script is for.
# Without it the intents compile, ship, and are invisible.
#
# Usage:  scripts/package-app.sh [output-dir]      (default: build)
# Env:    CONFIG=debug|release                    (default: release)
#         UNIVERSAL=1    for Apple silicon and Intel (default: this Mac's chip)

set -euo pipefail

OUTPUT_DIR="${1:-build}"
CONFIG="${CONFIG:-release}"
APP="$OUTPUT_DIR/Reticle.app"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Honour DEVELOPER_DIR when it is set — on machines where xcode-select points at
# the Command Line Tools there is no toolchain with the App Intents processors.
DEVELOPER_DIR_PATH="${DEVELOPER_DIR:-$(xcode-select -p)}"
if [ ! -d "$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain" ] && [ -d /Applications/Xcode.app ]; then
  DEVELOPER_DIR_PATH="/Applications/Xcode.app/Contents/Developer"
fi
export DEVELOPER_DIR="$DEVELOPER_DIR_PATH"
TOOLCHAIN="$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain"
PROCESSOR="$TOOLCHAIN/usr/bin/appintentsmetadataprocessor"
NL_PROCESSOR="$TOOLCHAIN/usr/bin/appintentsnltrainingprocessor"
PROTOCOL_LIST="$TOOLCHAIN/usr/share/swift/SwiftConstantValues/AppIntents.json"

WORK="$OUTPUT_DIR/.appintents"
mkdir -p "$WORK"

# ── 1. Constant-value extraction ─────────────────────────────────────────────
# The metadata processor reads .swiftconstvalues files that the compiler only
# emits when asked.  The protocol list ships with the toolchain, but wrapped in
# an object the frontend flag does not accept, so flatten it to a bare array.
BUILD_FLAGS=()
if [ -f "$PROTOCOL_LIST" ]; then
  FLAT_PROTOCOLS="$WORK/protocols.json"
  /usr/bin/python3 -c "
import json, sys
source = json.load(open(sys.argv[1]))
json.dump(source['constValueProtocols'] if isinstance(source, dict) else source, open(sys.argv[2], 'w'))
" "$PROTOCOL_LIST" "$FLAT_PROTOCOLS"
  BUILD_FLAGS=(
    -Xswiftc -emit-const-values
    -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file
    -Xswiftc -Xfrontend -Xswiftc "$FLAT_PROTOCOLS"
  )
else
  echo "warning: no App Intents protocol list in this toolchain — building without metadata" >&2
fi

# ── 2. Build ─────────────────────────────────────────────────────────────────
# The bundle keeps Sparkle in Contents/Frameworks, where the executable only
# looks when told to. Without this the app stops at launch.
BUILD_FLAGS+=(-Xlinker -rpath -Xlinker @executable_path/../Frameworks)

echo "Building ReticleApp ($CONFIG)…"
swift build -c "$CONFIG" --product ReticleApp ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}

BIN_PATH="$(swift build -c "$CONFIG" --product ReticleApp --show-bin-path)"

# ── 3. Assemble the bundle ───────────────────────────────────────────────────
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/ReticleApp" "$APP/Contents/MacOS/Reticle"
cp App/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# The other chip is built on its own and joined: building both at once goes
# through another build system, which leaves out the App Intents values.
if [ "${UNIVERSAL:-0}" = 1 ]; then
  case "$(uname -m)" in arm64) OTHER=x86_64 ;; *) OTHER=arm64 ;; esac
  echo "Building ReticleApp for ${OTHER}…"
  OTHER_FLAGS=(-c "$CONFIG" --product ReticleApp --triple "$OTHER-apple-macosx" --scratch-path ".build/other-chip"
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
  swift build "${OTHER_FLAGS[@]}"
  OTHER_BIN="$(swift build "${OTHER_FLAGS[@]}" --show-bin-path)/ReticleApp"
  lipo -create "$BIN_PATH/ReticleApp" "$OTHER_BIN" -output "$APP/Contents/MacOS/Reticle"
  lipo "$APP/Contents/MacOS/Reticle" -verify_arch arm64 x86_64
fi
chmod +x "$APP/Contents/MacOS/Reticle"

# Sparkle ships as a framework; copy it in when the build produced one.
if [ -d "$BIN_PATH/Sparkle.framework" ]; then
  mkdir -p "$APP/Contents/Frameworks"
  cp -R "$BIN_PATH/Sparkle.framework" "$APP/Contents/Frameworks/"
fi

# Every library the executable names by @rpath has to be in the bundle.
# No `grep -q`: it stops reading at the first match, otool then fails on the closed
# pipe, and pipefail turns that into a missing path.
otool -l "$APP/Contents/MacOS/Reticle" | grep "@executable_path/../Frameworks" >/dev/null \
  || { echo "error: Reticle would not find its frameworks" >&2; exit 1; }
otool -L "$APP/Contents/MacOS/Reticle" | awk '$1 ~ /^@rpath\// && $1 !~ /libswift/ { sub("@rpath/", "", $1); print $1 }' |
  while read -r library; do
    [ -e "$APP/Contents/Frameworks/$library" ] || { echo "error: $library is missing from the bundle" >&2; exit 1; }
  done

# ── 4. App Intents metadata ──────────────────────────────────────────────────
if [ ! -x "$PROCESSOR" ]; then
  echo "warning: appintentsmetadataprocessor not found — Shortcuts will not see Reticle's actions" >&2
  echo "Built $APP"
  exit 0
fi

CONST_VALUES="$WORK/constvalues.txt"
find "$BIN_PATH/ReticleApp.build" -name '*.swiftconstvalues' > "$CONST_VALUES" 2>/dev/null || true
if [ ! -s "$CONST_VALUES" ]; then
  echo "warning: no .swiftconstvalues produced — skipping App Intents metadata" >&2
  echo "Built $APP"
  exit 0
fi

SOURCES="$WORK/sources.txt"
find "$ROOT/App" -name '*.swift' > "$SOURCES"

ARCH="$(uname -m)"
TRIPLE="${ARCH}-apple-macos13.0"
XCODE_BUILD_VERSION="$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')"

echo "Extracting App Intents metadata…"
"$PROCESSOR" \
  --output "$APP/Contents/Resources" \
  --toolchain-dir "$TOOLCHAIN" \
  --module-name ReticleApp \
  --sdk-root "$(xcrun --show-sdk-path)" \
  --xcode-version "${XCODE_BUILD_VERSION:-0}" \
  --platform-family macOS \
  --deployment-target 13.0 \
  --target-triple "$TRIPLE" \
  --source-file-list "$SOURCES" \
  --swift-const-vals-list "$CONST_VALUES"

# Siri phrase training data.  Best-effort: the actions still appear in the
# Shortcuts app without it, so a failure here is not fatal.
if [ -x "$NL_PROCESSOR" ]; then
  "$NL_PROCESSOR" \
    --infoplist-path "$APP/Contents/Info.plist" \
    --temp-dir-path "$WORK/nl" \
    --archive-path "$APP" \
    --app-shortcuts-path "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata" \
    >/dev/null 2>&1 || echo "note: Siri phrase training skipped" >&2
fi

echo "Built $APP with App Intents metadata"
