#!/bin/bash
# Runs the app in a simulator against the mock panel, one launch per screen.
set -u
mkdir -p shots
APP=$(find build/Build/Products -name TATV.app -type d | head -1); ID=app.taplus.tatv
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[(k,x) for k,v in d.items() if "iOS-26" in k for x in v if "iPhone" in x["name"] and "Pro" in x["name"]]
c.sort(key=lambda t:([int(n) for n in t[0].split("iOS-")[1].split("-")], "Max" not in t[1]["name"], t[1]["name"])); print(c[-1][1]["udid"])')
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4
xcrun simctl install "$UDID" "$APP"
shot() { # name, seconds, launch arguments
  local name=$1 wait=$2; shift 2
  xcrun simctl terminate "$UDID" $ID 2>/dev/null
  xcrun simctl launch --console-pty "$UDID" $ID -language ar "$@" > "shots/$name.log" 2>&1 &
  sleep "$wait"; xcrun simctl io "$UDID" screenshot "shots/$name.png" >/dev/null
}
S="-testServer http://127.0.0.1:8099"
shot login 6
shot home 16 $S -startTab home
shot live 9 $S -startTab live
shot movies 9 $S -startTab movies
shot shows 9 $S -startTab shows
shot search 8 $S -startTab search
shot english 8 $S -startTab home -language en
shot play-live 14 $S -testPlay live
shot play-mp4 14 $S -testPlay mp4
shot play-mkv 18 $S -testPlay mkv
xcrun simctl terminate "$UDID" $ID 2>/dev/null
cp -R ~/Library/Logs/DiagnosticReports shots/crashes 2>/dev/null
grep -hE "TEST|Fatal|error" shots/*.log | tail -80
bad=0
for kind in live mp4 mkv; do grep -qE "TEST engine=.* phase=playing position=([1-9]|0\.[5-9])" "shots/play-$kind.log" && echo "PASS plays $kind" || { echo "FAIL plays $kind"; bad=1; }; done
exit $bad
