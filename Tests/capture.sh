#!/bin/bash
# Runs the app in a simulator against the mock panel, one launch per screen. Each part runs on its own machine.
set -u
PART=${1:?screens, playback or room}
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
  limit 150 xcrun simctl launch --stdout="$PWD/shots/$name.log" --stderr="$PWD/shots/$name.log" "$UDID" $ID -language ar "$@" || say "launch problem: $name"
  # Slow machines need longer to open the app, so the clock starts once its lists are ready.
  case "$*" in *testServer*) for _ in $(seq 1 45); do grep -q "TEST live=" "shots/$name.log" 2>/dev/null && break; sleep 1; done;; esac
  sleep "$wait"
  for _ in 1 2 3; do limit 40 xcrun simctl io "$UDID" screenshot "shots/$name.png" >/dev/null 2>&1 && break; say "no screenshot: $name"; done
  say "done $name"
}
# Share of strongly coloured pixels where the video is. The logs can say "playing" while the screen is black.
picture() { # name, top and bottom of the video as fractions of the screen
  sips -s format bmp -Z 600 "shots/$1.png" --out "shots/$1.bmp" >/dev/null 2>&1
  python3 - "shots/$1.bmp" "$2" "$3" <<'PY' && echo "PASS picture in $1" || { echo "FAIL no picture in $1"; bad=1; }
import struct, sys
d = open(sys.argv[1], "rb").read(); at = struct.unpack_from("<I", d, 10)[0]; w, h = struct.unpack_from("<ii", d, 18); n = struct.unpack_from("<H", d, 28)[0] // 8
row = (w * n + 3) // 4 * 4; rows = abs(h); hit = seen = 0
for y in range(int(rows * float(sys.argv[2])), int(rows * float(sys.argv[3]))):
    line = at + (rows - 1 - y if h > 0 else y) * row
    for x in range(w):
        p = d[line + x * n:line + x * n + 3]; seen += 1; hit += max(p) - min(p) > 110
print(f"coloured {hit / seen:.3f}"); sys.exit(hit / seen < 0.15)
PY
  rm -f "shots/$1.bmp"
}
newroom() { python3 -c 'import secrets; print("".join(secrets.choice("23456789ABCDEFGHJKMNPQRSTUVWXYZ") for _ in range(12)))'; }
bad=0
S="-testServer http://127.0.0.1:8099"
case $PART in
screens)
shot login 6
shot home 16 $S -startTab home
shot match-card 26 $S -startTab home -testTeams 1 -testMatch 1
shot home-team 22 $S -startTab home -testScroll 1
shot matches 14 $S -startSection matches
shot films 14 $S -startSection movies
shot teams 14 $S -testOpen teams
shot account 9 $S -startTab account
shot home-cinema 14 $S -startTab home -theme cinema
shot settings 10 $S -testOpen settings
shot editor 10 $S -testOpen editor
shot themes 9 $S -testOpen themes -theme violet
shot movie 12 $S -testOpen movie
shot guide 12 $S -testOpen guide -theme emerald
shot bein 12 $S -testOpen bein
shot night 14 $S -testOpen night
shot multi 14 $S -testOpen multi
shot live 14 $S -startTab live
shot movies 14 $S -testOpen movies
shot shows 14 $S -testOpen shows
shot search 8 $S -startTab search
shot search-close 14 $S -startTab search -testSearch "crystl nihgt"
shot sorted 14 $S -testOpen movies -testOrder rating
shot sections 12 $S -testOpen movies -testSections 1
shot english 18 $S -startTab home -language en
# The typeface isn't in the repository, so its loader is checked with one of the Mac's own fonts.
python3 Tests/pack_font.py "/System/Library/Fonts/Supplemental/Arial Unicode.ttf" "$PWD/shots/test.dat"
shot font 10 $S -startTab home -testFont "$PWD/shots/test.dat"; rm -f shots/test.dat
# Last, because every launch after this asks who is watching.
shot profiles 16 $S -testProfiles 1
;;
playback)
shot play-live 25 $S -testPlay live
shot play-mp4 25 $S -testPlay mp4
shot play-mkv 14 $S -testPlay mkv
shot resume 7 $S -testPlay resume
shot jump 16 $S -testPlay jump
shot download 34 $S -testPlay download
shot downloads 9 $S -testOpen downloads
shot play-twin 22 $S -testPlay twin
shot fun 62 $S -testFun 1
shot recap 9 $S -testOpen recap
shot mine 8 $S -testOpen mine
shot outside 24 $S -startTab home -testOutside 1
# Another app in front shows the Dynamic Island.
limit 60 xcrun simctl launch "$UDID" com.apple.Preferences; sleep 5
limit 30 xcrun simctl io "$UDID" screenshot shots/island.png
shot widgets 10 $S -testOpen widgets
;;
room)
shot warm-up 8 $S # The first launch on a cold simulator is slow.
# Watch room, both ways round. The friend is a separate program on the real relays.
ROOM=$(newroom)
./friend guest "$ROOM" 45 > shots/friend-guest.log 2>&1 & F=$!
shot room-host 22 $S -testRoom "$ROOM" -testRole host -testPlay mp4
wait $F
ROOM=$(newroom)
limit 20 xcrun simctl terminate "$UDID" $ID 2>/dev/null
shot_guest() { shot room-guest 24 $S -testRoom "$ROOM" -testRole guest; }
./friend host "$ROOM" 90 > shots/friend-host.log 2>&1 & F=$!
shot_guest; wait $F
;;
esac
xcrun simctl terminate "$UDID" $ID 2>/dev/null
cp -R ~/Library/Logs/DiagnosticReports shots/crashes 2>/dev/null
grep -hE "TEST|Fatal|error" shots/*.log | tail -260
case $PART in
screens)
grep -hE "TEST (multi|night|football|team|photo)" shots/*.log
grep -qE "TEST football leagues=[1-9][0-9]* matches=[1-9][0-9]*" shots/home-team.log && grep -q "TEST team=" shots/match-card.log && grep -hE "TEST photo" shots/*.log | grep -vq "player=none" && echo "PASS real matches" || { echo "FAIL matches"; bad=1; }
grep -q "TEST multi tiles=3 playing=3 audible=1" shots/multi.log && echo "PASS several channels at once" || { echo "FAIL multi"; bad=1; }
grep -q "TEST night picks=3" shots/night.log && echo "PASS tonight" || { echo "FAIL tonight"; bad=1; }
grep -qE "TEST font=Arial" shots/font.log && echo "PASS typeface loads" || { echo "FAIL typeface"; bad=1; }
grep -q "TEST profiles apart=1 back=1 saved=1" shots/profiles.log && echo "PASS profiles" || { echo "FAIL profiles"; bad=1; }
;;
playback)
grep -qE "TEST item=Crystal One HD .* phase=playing" shots/play-twin.log && echo "PASS switches a dead channel" || { echo "FAIL twin"; bad=1; }
ls "$APP/PlugIns"; grep -h "TEST" shots/outside.log
grep -qE "TEST board watching=[1-9] channels=[1-9] pictures=[1-9] hidden=1" shots/outside.log && echo "PASS widget board" || { echo "FAIL widget board"; bad=1; }
grep -q "TEST links play=1 page=1" shots/outside.log && echo "PASS links" || { echo "FAIL links"; bad=1; }
grep -q "TEST activity started=1" shots/outside.log && echo "PASS live activity" || { echo "FAIL live activity"; bad=1; }
grep -qE "TEST fun queue=[1-9][0-9]* moved=1 counted=1 finished=[1-9]" shots/fun.log && echo "PASS personal channel and recap" || { echo "FAIL fun"; bad=1; }
grep -h "TEST item" shots/resume.log | sed "s/.*TEST/resume/"; grep -h "TEST item" shots/jump.log | sed "s/.*TEST/jump/"
grep -qE "phase=playing position=1[3-9]" shots/resume.log && ! grep -qE "phase=playing position=[0-9]\." shots/resume.log && echo "PASS resumes at the saved place" || { echo "FAIL resume"; bad=1; }
for name in play-live play-mkv resume jump; do picture $name 0.37 0.63; done
for kind in live mp4 mkv; do grep -qE "TEST item=.* phase=playing position=([1-9]|0\.[5-9])" "shots/play-$kind.log" && echo "PASS plays $kind" || { echo "FAIL plays $kind"; bad=1; }; done
grep -q "TEST download saved=1" shots/download.log && grep -qE "TEST offline phase=playing position=[1-9]" shots/download.log && echo "PASS download plays offline" || { echo "FAIL download"; bad=1; }
;;
room)
cat shots/friend-*.log; echo "guest:"; grep "TEST room" shots/room-guest.log | sed "s/.*TEST room//" | uniq
picture room-host 0.1 0.36; picture room-guest 0.1 0.36
for r in guest host; do grep -q "^PASS" "shots/friend-$r.log" || bad=1; done
# As a guest the app must have opened the host's movie, played it, and paused with it near 0:15.
grep -qE "TEST room .*item=ليل الكريستال playing=1" shots/room-guest.log && grep -qE "TEST room .*item=ليل الكريستال playing=0 position=1[3-7]" shots/room-guest.log && echo "PASS follows host" || { echo "FAIL follows host"; bad=1; }
;;
esac
exit $bad
