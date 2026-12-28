#!/bin/bash
# Runs a self-test on Linux in a fresh profile, screenshotting each MARK (as ../antarjala's).
#   TEST=input tools/selftest/run-linux.sh <binary> <out-dir> [window class]
# The script is tools/selftest/$TEST.test here, else Antarjāla's (the same scripts).
B=$1; R=$2; CLASS=${3:-jnanadvara}; IN=${4:-20}
rm -rf "$R"; mkdir -p "$R/home"
echo '{"space":0,"spaces":[{"name":"Home","active":1,"tabs":[{"url":"","title":""}]}]}' > "$R/home/session.json"
echo '{"theme":"light","shield":false}' > "$R/home/settings.json"
D=$(cd "$(dirname "$0")" && pwd)
export LC_ALL=C.UTF-8; unset LANGUAGE # the scripts' names and labels are English
# "TEST=one two": the browser is closed after the first and started again in the same profile for the second.
for N in ${TEST:-full}; do
T=$D/$N.test
[ -f "$T" ] || T=$D/../../../antarjala/tools/selftest/$N.test
SEARCH_HOME="$R/home" SEARCH_TEST="$T" timeout 240 "$B" 2>"$R/err.log" | while IFS= read -r line; do
  echo "$line"
  case "$line" in MARK*)
    n=${line#MARK }; sleep 1
    # 1288x828 is the window with GTK's plain 4 px frame, as it is when nothing composites (Xvfb).
    L=$(xwininfo -root -tree | grep -F "(\"$CLASS\" \"$CLASS\")" | grep -E '1320x860|1370x910|1288x828' | head -1)
    ID=$(echo "$L" | awk '{print $1}'); C="-crop 1280x820+$IN+$IN +repage"; case "$L" in *1288x828*) C="-crop 1280x820+4+4 +repage";; esac
    # A window the test made another size (`resize`): the whole of it, less its shadow.
    [ -n "$ID" ] || { ID=$(xwininfo -root -tree | grep -F "(\"$CLASS\" \"$CLASS\")" | grep -vE ' (1|10|200)x' | head -1 | awk '{print $1}'); C="-trim +repage"; }
    # Only this window, read from X (covered or not): nothing else on the screen is captured.
    [ -n "$ID" ] && timeout 10 import -window "$ID" "$R/w.png" && convert "$R/w.png" $C "$R/$n.png";;
  esac
done
cat "$R/home/test-report.txt" >> "$R/report.txt" 2>/dev/null
done
rm -f "$R/w.png"
