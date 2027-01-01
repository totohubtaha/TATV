#!/bin/bash
# Runs the app in a simulator against the mock panel, one launch per screen. Each part runs on its own machine.
set -u
PART=${1:?screens, playback, record, room or cinema}
NAME=${NAME:-TATV}; ID=${ID:-app.taplus.tatv}
say() { echo "$(date +%T) $*"; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; } # macOS has no timeout command
mkdir -p shots
APP=$(find build-sim/Build/Products -name "$NAME.app" -type d | head -1)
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
  # If the old copy is still open, a launch only brings it back and the new arguments are ignored.
  for _ in 1 2 3; do limit 60 xcrun simctl terminate "$UDID" $ID 2>/dev/null; pgrep -f "$NAME.app/$NAME" >/dev/null || break; sleep 3; done
  limit 150 xcrun simctl launch --stdout="$PWD/shots/$name.log" --stderr="$PWD/shots/$name.log" "$UDID" $ID -language ar "$@" || say "launch problem: $name"
  # Slow machines need longer to open the app, so the clock starts once its lists are ready.
  case "$*" in *testServer*) for _ in $(seq 1 45); do grep -q "TEST live=" "shots/$name.log" 2>/dev/null && break; sleep 1; done;; esac
  sleep "$wait"; limit 30 xcrun simctl io "$UDID" screenshot "shots/$name.png" >/dev/null 2>&1 || say "no screenshot: $name"
  say "done $name"
}
newroom() { python3 -c 'import secrets; print("".join(secrets.choice("23456789ABCDEFGHJKMNPQRSTUVWXYZ") for _ in range(12)))'; }
bad=0
S="-testServer http://127.0.0.1:8099"
case $PART in
screens)
shot login 6
shot home 16 $S -startTab home
shot home-cinema 14 $S -startTab home -theme cinema
shot settings 10 $S -testOpen settings
shot editor 10 $S -testOpen editor
shot themes 9 $S -testOpen themes -theme violet
shot movie 12 $S -testOpen movie
shot guide 12 $S -testOpen guide -theme emerald
shot live 14 $S -startTab live
shot live-team 22 $S -startTab live -testTeam 1
shot live-sport 12 $S -startTab live -testShelf sport
shot live-filter 10 $S -startTab live -testShelf filter
shot teams 14 $S -testOpen team
shot team-play 26 $S -testTeam 1 -testPlayTeam 1
shot movies 14 $S -testShelf movies
shot shows 12 $S -testShelf shows
shot record 9 $S -testOpen record
shot library 8 $S -startTab library
shot search 8 $S -startTab search
shot english 18 $S -startTab home -language en
# The typeface isn't in the repository, so its loader is checked with one of the Mac's own fonts.
python3 Tests/pack_font.py "/System/Library/Fonts/Supplemental/Arial Unicode.ttf" "$PWD/shots/test.dat"
shot font 10 $S -startTab home -testFont "$PWD/shots/test.dat"; rm -f shots/test.dat
# Last, because every launch after this asks who is watching.
shot profiles 16 $S -testProfiles 1
;;
cinema)
shot c-login 8
shot c-home 20 $S -startTab home
shot c-home2 18 $S -startTab home -testScroll 1
shot c-movies 16 $S -testShelf movies
shot c-more 12 $S -testShelf more
shot c-live 14 $S -testShelf live
shot c-movie 14 $S -testOpen movie
shot c-show 14 $S -testOpen show
shot c-search 9 $S -startTab search
shot c-play 24 $S -testPlay mp4 -testControls 1
shot c-next 16 $S -testPlay next
shot c-resume 16 $S -startTab home
shot c-list 9 $S -startTab library
shot c-english 16 $S -startTab home -language en
shot c-profiles 18 $S -testProfiles 1
;;
playback)
shot play-live 25 $S -testPlay live
shot play-mp4 25 $S -testPlay mp4
shot play-mkv 28 $S -testPlay mkv
shot download 34 $S -testPlay download
shot downloads 9 $S -testOpen downloads
;;
record)
shot next 15 $S -testPlay next
shot rec-hold 36 $S -testRecord hold -testControls 1
shot rec-watch 68 $S -testRecord watch -testControls 1
shot rec-one 74 $S -testRecord one -testControls 1
# With another app in front the recording has to carry on.
shot rec-background 14 $S -testRecord background
limit 60 xcrun simctl launch "$UDID" com.apple.Preferences; sleep 22
grep -h "TEST record during" shots/rec-background.log | tail -1 | sed 's/^/away: /'
shot rec-fill 42 $S -testRecord library
shot library-full 8 $S -startTab library
shot home-next 12 $S -startTab home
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
shot_guest() { shot room-guest 30 $S -testRoom "$ROOM" -testRole guest; }
./friend host "$ROOM" 55 > shots/friend-host.log 2>&1 & F=$!
shot_guest; wait $F
;;
esac
xcrun simctl terminate "$UDID" $ID 2>/dev/null
cp -R ~/Library/Logs/DiagnosticReports shots/crashes 2>/dev/null
grep -hE "TEST|Fatal|error" shots/*.log | tail -80
case $PART in
cinema)
grep -qE "TEST item=.* phase=playing position=([1-9]|0\.[5-9])" shots/c-play.log && echo "PASS plays a film" || { echo "FAIL plays a film"; bad=1; }
grep -q "TEST next .*counting=1" shots/c-next.log && echo "PASS next episode" || { echo "FAIL next"; bad=1; }
grep -q "TEST profiles apart=1 back=1 saved=1" shots/c-profiles.log && echo "PASS profiles" || { echo "FAIL profiles"; bad=1; }
;;
screens)
grep -h "TEST team" shots/*.log
grep -qE "TEST team=Real Madrid .*sure=beIN SPORTS 2 usual=[1-9].* crests=1" shots/live-team.log && echo "PASS finds the match's channel" || { echo "FAIL match channel"; bad=1; }
grep -qE "TEST team playing=AR: beIN SPORTS 2 .*phase=playing" shots/team-play.log && echo "PASS opens the match's channel" || { echo "FAIL opens match"; bad=1; }
grep -qE "TEST font=Arial" shots/font.log && echo "PASS typeface loads" || { echo "FAIL typeface"; bad=1; }
grep -q "TEST profiles apart=1 back=1 saved=1" shots/profiles.log && echo "PASS profiles" || { echo "FAIL profiles"; bad=1; }
;;
playback)
for kind in live mp4 mkv; do grep -qE "TEST item=.* phase=playing position=([1-9]|0\.[5-9])" "shots/play-$kind.log" && echo "PASS plays $kind" || { echo "FAIL plays $kind"; bad=1; }; done
grep -q "TEST download saved=1" shots/download.log && grep -qE "TEST offline phase=playing position=[1-9]" shots/download.log && echo "PASS download plays offline" || { echo "FAIL download"; bad=1; }
;;
record)
grep -hoE "TEST (record|library|next).*" shots/*.log | grep -v during | tail -90
grep -q "TEST next .*counting=1" shots/next.log && grep -qE "TEST next item=.*(2|٢) counting=0" shots/next.log && echo "PASS next episode counts down" || { echo "FAIL next"; bad=1; }
for k in watch one; do
  f=shots/rec-$k.log
  grep -qE "TEST record during seconds=[1-9][0-9]\." $f && grep -qE "TEST record replay .*phase=playing.*phone=1" $f && grep -qE "TEST record live .*phase=playing.*phone=0" $f && grep -qE "TEST record after .*active=0.*phase=playing" $f && echo "PASS records and replays ($k)" || { echo "FAIL records ($k)"; bad=1; }
  grep -qE "TEST record saved .*phase=playing position=1[0-9]" $f && grep -qE "TEST record sought .*phase=playing position=(2[5-9]|3)" $f && grep -qE "TEST record length=[1-9][0-9].* marks=1 picture=1" $f && echo "PASS plays the recording ($k)" || { echo "FAIL recording ($k)"; bad=1; }
done
grep -q "TEST record relayed=0 blocked=0" shots/rec-watch.log && grep -q "TEST record relayed=1 blocked=1" shots/rec-one.log && echo "PASS shares one connection" || { echo "FAIL shares"; bad=1; }
grep -qE "TEST record during seconds=[4-9][0-9]\." shots/rec-background.log && echo "PASS records in the background" || { echo "FAIL background"; bad=1; }
grep -q "TEST library entries=[1-9].* pictures=[1-9].* plans=1" shots/rec-fill.log && echo "PASS library" || { echo "FAIL library"; bad=1; }
;;
room)
cat shots/friend-*.log
for r in guest host; do grep -q "^PASS" "shots/friend-$r.log" || bad=1; done
# As a guest the app must have opened the host's movie, played it, and paused with it near 0:15.
grep -qE "TEST room .*item=ليل الكريستال playing=1" shots/room-guest.log && grep -qE "TEST room .*item=ليل الكريستال playing=0 position=1[4-6]" shots/room-guest.log && echo "PASS follows host" || { echo "FAIL follows host"; bad=1; }
;;
esac
exit $bad
