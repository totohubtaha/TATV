#!/bin/bash
# Runs the app in a simulator against the mock panel, one launch per screen.
set -u
say() { echo "$(date +%T) $*"; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; } # macOS has no timeout command
mkdir -p shots
APP=$(find build-sim/Build/Products -name TATV.app -type d | head -1); ID=app.taplus.tatv
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[(k,x) for k,v in d.items() if "iOS-26" in k for x in v if "iPhone" in x["name"] and "Pro" in x["name"]]
c.sort(key=lambda t:([int(n) for n in t[0].split("iOS-")[1].split("-")], "Max" not in t[1]["name"], t[1]["name"])); print(c[-1][1]["udid"])')
say "boot $UDID"; xcrun simctl boot "$UDID"; limit 300 xcrun simctl bootstatus "$UDID" -b | tail -1; say booted
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4
limit 120 xcrun simctl install "$UDID" "$APP"; say installed
shot() { # name, seconds, launch arguments
  local name=$1 wait=$2; shift 2
  limit 20 xcrun simctl terminate "$UDID" $ID 2>/dev/null
  limit 60 xcrun simctl launch --stdout="$PWD/shots/$name.log" --stderr="$PWD/shots/$name.log" "$UDID" $ID -language ar "$@" || say "launch problem: $name"
  sleep "$wait"; limit 30 xcrun simctl io "$UDID" screenshot "shots/$name.png" >/dev/null 2>&1 || say "no screenshot: $name"
  say "done $name"
}
S="-testServer http://127.0.0.1:8099"
shot login 6
shot home 16 $S -startTab home
shot live 14 $S -startTab live
shot movies 18 $S -startTab movies
shot shows 14 $S -startTab shows
shot search 8 $S -startTab search
shot english 18 $S -startTab home -language en
shot play-live 25 $S -testPlay live
shot play-mp4 25 $S -testPlay mp4
shot play-mkv 28 $S -testPlay mkv
xcrun simctl terminate "$UDID" $ID 2>/dev/null
cp -R ~/Library/Logs/DiagnosticReports shots/crashes 2>/dev/null
grep -hE "TEST|Fatal|error" shots/*.log | tail -80
bad=0
for kind in live mp4 mkv; do grep -qE "TEST item=.* phase=playing position=([1-9]|0\.[5-9])" "shots/play-$kind.log" && echo "PASS plays $kind" || { echo "FAIL plays $kind"; bad=1; }; done
exit $bad
