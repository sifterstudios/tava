#!/bin/sh
# Retakes every iPhone or iPad screen used in the App Store images, from the app running
# with demo data. Run it again after the app's screens change, then run compose.mjs.
#
#   capture-ios.sh iphone "<agent-device command>" <path to Tava.app on the simulator's Mac>
#   capture-ios.sh ipad   "<agent-device command>" <path to Tava.app on the simulator's Mac>
#
# The second argument is an agent-device command bound to one simulator: iPhone 17 Pro Max
# (1320 x 2868) or iPad Pro 13-inch (2752 x 2064 in landscape). In T3 Code, `device_open`
# returns it. Elsewhere: "agent-device --platform ios --udid <simulator id>".
# Build the app first:
#   xcodebuild -project Tava.xcodeproj -scheme Tava -destination 'generic/platform=iOS Simulator' \
#     -derivedDataPath build/ios build
#
# The demo data is seeded, so labels such as "Play 45 minutes" are the same on every run.
# If the plan's length or the Paradiddle row changes in the app, change them here.
set -eu

device=$1
AD=$2
app=$3
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../raw/$device"
bundle=no.sifterstudios.tava
play='label="Play 45 minutes"'
paradiddle='label="Rudiments, Paradiddle, 153 BPM, target 160, Favourite"'

case $device in
  iphone) density=3; size=1320x2868 ;;
  ipad)   density=2; size=2752x2064 ;;
  *) echo "first argument: iphone or ipad" >&2; exit 2 ;;
esac

mkdir -p "$out"

launch() { # launch arguments, one per word
  args=""
  for a in "$@"; do args="$args --launch-args $a"; done
  # shellcheck disable=SC2086
  $AD open $bundle --relaunch --no-snapshot $args >/dev/null
  sleep 4   # screens draw themselves in; let them settle
}

shot() { # name
  $AD screenshot "$out/$1.png" --pixel-density $density --normalize-status-bar >/dev/null
  got=$(file "$out/$1.png" | sed -n 's/.* \([0-9]*\) x \([0-9]*\),.*/\1x\2/p')
  [ "$got" = "$size" ] || { echo "$1.png is $got, expected $size" >&2; exit 1; }
  echo "$device/$1.png $got"
}

$AD install $bundle "$app" >/dev/null

# 1. Today: the planned session and the reason for it.
launch -demoDataDark
# Rotate once. Rotating a second time leaves the app in half the screen.
if [ "$device" = ipad ]; then $AD orientation landscape-left >/dev/null; sleep 2; fi
$AD wait 'label="Today"' 20000 >/dev/null
# On iPad the play button is under the plan. Bring it wholly into view.
if [ "$device" = ipad ]; then $AD scroll down 0.13 >/dev/null; sleep 1; fi
shot 01-today

# 2. The guided session, a few bars into the first exercise. The demo's simulated hits
#    drift ahead of the click after half a minute on a simulator, so take it early.
if [ "$device" = ipad ]; then
  # On iPad the play button is under the plan, below the fold in landscape, and the
  # device tool reports it as covered there. Press it where it sits after scrolling down.
  $AD scroll bottom >/dev/null; sleep 1
  $AD press 562 281 >/dev/null
else
  $AD press "$play" >/dev/null
fi
sleep 17
shot 02-session

# 7. The Lock Screen activity of that same session (iPhone). After each install, iOS asks
#    "Allow Live Activities from Tava?" under the activity, and the time after that whether
#    to go on allowing them. This script installs the app on each run, so it cannot get
#    past them: the README says how to answer both and take this one screen by hand. A
#    press by label from here would bring the app back to the front.
if [ "$device" = iphone ]; then
  $AD lock-screen lock >/dev/null
  sleep 7   # sooner, the activity can still show its placeholder
  shot 07-lock-screen
  $AD lock-screen unlock >/dev/null
fi

# 3. An exercise Tava has listened to: a mark under every note.
launch -startTab library -demoDataDark
$AD fill 'label="Search exercises"' Paradiddle >/dev/null
sleep 1
if [ "$device" = ipad ]; then
  $AD press 830 206 >/dev/null   # the first result; reported as covered, as above
else
  $AD press "$paradiddle" >/dev/null
fi
sleep 2
shot 03-notes

# 4. The same exercise further down: the tempo to play next, and the tempo over time.
#    Scrolled until "Next" leads the page: part-way, the pinned "Notation" heading sits
#    over the notes. Three short scrolls land more evenly than one long one.
if [ "$device" = iphone ]; then steps="330 190 48"; else steps="330 150 44"; fi
for pixels in $steps; do $AD scroll down --pixels "$pixels" >/dev/null; sleep 1; done
shot 04-next

# 5 and 6. Insights: the balance wheel, then what affects your playing.
launch -startTab insights -demoDataDark
if [ "$device" = iphone ]; then
  $AD scroll down 0.7 >/dev/null; sleep 1
  shot 05-wheel
  $AD scroll down "${HELPS_SCROLL:-0.55}" >/dev/null; sleep 1
  shot 06-what-helps
else
  # In landscape the wheel and the list sit side by side, and fit without scrolling.
  shot 05-insights
fi

# 8. The tempo dial and the subdivision row, in a session timed by hand.
launch -demoScreen session -demoDataDark
sleep 3
if [ "$device" = iphone ]; then shot 08-tempo-dial; else shot 06-tempo-dial; fi

$AD close >/dev/null 2>&1 || true
