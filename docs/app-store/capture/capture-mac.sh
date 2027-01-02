#!/bin/sh
# Retakes every Mac screen used in the App Store images. Run it on a Mac, from anywhere in
# the repo, with someone logged in at the screen (SSH is fine). Then run compose.mjs.
#
#   docs/app-store/capture/capture-mac.sh
#
# It builds a debug Mac app signed to run locally, loads MacShot.m into it, and lets the
# app draw its own 1440 x 900 pt window: 2880 x 1800 px on a Retina display. Nothing
# needs screen-recording or accessibility permission.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
out="$here/../raw/mac"
build="$repo/build/mac"
mkdir -p "$out"

if [ -z "${TAVA_APP:-}" ]; then
  xcodebuild -project "$repo/Tava.xcodeproj" -scheme Tava -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$build" \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
    PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS= build >"$build.log" 2>&1 \
    || { tail -20 "$build.log" >&2; exit 1; }
  TAVA_APP="$build/Build/Products/Debug/Tava.app"
fi

lib="$repo/build/MacShot.dylib"
clang -dynamiclib -fobjc-arc -framework AppKit -o "$lib" "$here/MacShot.m"

shot() { # name, seconds to wait, control to press or "", launch arguments...
  name=$1; wait=$2; press=$3; shift 3
  DYLD_INSERT_LIBRARIES="$lib" TAVA_SHOT_OUT="$out/$name.png" TAVA_SHOT_SIZE=1440x900 \
    TAVA_SHOT_WAIT="$wait" TAVA_SHOT_PRESS="$press" \
    "$TAVA_APP/Contents/MacOS/Tava" "$@" 2>&1 | grep MacShot
  size=$(sips -g pixelWidth -g pixelHeight "$out/$name.png" | awk '/pixel/ {printf "%s ", $2}')
  [ "$size" = "2880 1800 " ] || { echo "$name.png is $size, expected 2880 1800" >&2; exit 1; }
}

# `-demoOpen <name>` must come before `-demoDataDark` (see Tava/Support/Platform.swift).
shot 01-today    3  ""                -demoDataDark
shot 02-session  17 "Play 45 minutes" -demoDataDark
shot 03-notes    3  ""                -demoOpen Paradiddle -demoDataDark
shot 04-insights 3  ""                -startTab insights -demoDataDark
shot 05-light    3  ""                -demoOpen "Flam accent" -demoDataLight
