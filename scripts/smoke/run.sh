#!/usr/bin/env bash
# Runs the packaged app on a CI Mac and photographs it. Results go to smoke-out/.
set -uo pipefail
OUT="$PWD/smoke-out"; mkdir -p "$OUT"
ID=io.reticle.app
D="$PWD/driver"
swiftc -O scripts/smoke/driver.swift -o "$D" || exit 1
shot() { screencapture -x "$OUT/$1.png"; }
log() { echo "$@" | tee -a "$OUT/log.txt"; }

csrutil status | tee -a "$OUT/log.txt"
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
  for service in ScreenCapture Accessibility PostEvent ListenEvent; do
    sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('kTCCService$service','$ID',0,2,4,1,'UNUSED',0);" 2>&1 | tee -a "$OUT/log.txt"
  done
done
sudo killall tccd 2>/dev/null

defaults write $ID onboardingCompleted -bool true
defaults write $ID SUEnableAutomaticChecks -bool false
defaults write $ID SUHasLaunchedBefore -bool true
log "$("$D" info)"

"$D" pattern & PATTERN=$!
sleep 3
open build/Reticle.app; sleep 6
pgrep -lx Reticle | tee -a "$OUT/log.txt"
shot 01-start

# ── Region capture returns what was selected ────────────────────────────────
"$D" key 19 cmd shift; sleep 4; shot 02-overlay
"$D" drag 300 120 660 360; sleep 3; shot 03-selected
sample Reticle 1 -file "$OUT/sample.txt" >/dev/null 2>&1
# macOS may ask once more, when it likes, with a dialog over the region: allow it and retry.
W=$("$D" info | sed 's/.*0.0, 0.0, \([0-9]*\).*/\1/'); H=$("$D" info | sed 's/.*, \([0-9]*\)\.0) x.*/\1/')
RESULT="FAIL no file"
for try in 1 2 3 4; do
  "$D" click $((W / 2)) $((H * 367 / 768)); sleep 2
  rm -rf ~/Pictures/Reticle; "$D" key 19 cmd shift; sleep 4; "$D" drag 300 120 660 360; sleep 3
  FILE="$(find ~/Pictures/Reticle -type f 2>/dev/null | head -1)"
  [ -n "$FILE" ] || { shot "04-no-file-$try"; continue; }
  cp "$FILE" "$OUT/05-region-result.png"
  "$D" crop "$OUT/01-start.png" "$OUT/05-region-expected.png" 300 120 360 240
  RESULT="$("$D" compare "$OUT/05-region-result.png" "$OUT/05-region-expected.png" | tr '\n' ' ')"
  case "$RESULT" in *PASS*) break ;; esac
done
log "region (try $try): $RESULT"

# ── Annotate, then capture ──────────────────────────────────────────────────
"$D" key 19 cmd shift; sleep 3; "$D" key 0; sleep 1; "$D" drag 330 200 600 240; sleep 1; shot 07-arrow
# Below y 150: the tool options sit above it and would take the drag.
"$D" key 7; sleep 1; "$D" drag 320 260 440 320; sleep 1; "$D" key 11; sleep 1; "$D" drag 460 260 580 320; sleep 1; shot 07b-effects
"$D" key 12; sleep 1; "$D" drag 300 120 660 360; sleep 3
FILE="$(find ~/Pictures/Reticle -type f | xargs ls -t | head -1)"; cp "$FILE" "$OUT/08-annotated.png"
# The first two should differ from the plain capture, the last should not.
for effect in "pixelate 20" "blur 160" "untouched 290"; do
  set -- $effect; w=120; [ "$1" = untouched ] && w=60
  "$D" crop "$OUT/08-annotated.png" /tmp/after.png "$2" 140 $w 60
  "$D" crop "$OUT/05-region-result.png" /tmp/before.png "$2" 140 $w 60
  log "effect $1, against the plain capture: $("$D" compare /tmp/after.png /tmp/before.png | grep -o 'difference [0-9.]*')"
done

# ── Full screen, right after, with the preview of the last one still up ─────
"$D" key 20 cmd ctrl; sleep 4; shot 06-fullscreen
FILE="$(find ~/Pictures/Reticle -type f 2>/dev/null | xargs ls -t 2>/dev/null | head -1)"
[ -n "$FILE" ] && cp "$FILE" "$OUT/06-fullscreen-result.png"

# ── Windows ─────────────────────────────────────────────────────────────────
menu() { # menu name item [subitem]
  osascript - "$@" <<'A' 2>&1 | tee -a "$OUT/log.txt"
on run argv
  tell application "System Events" to tell process "Reticle"
    set n to count of menu bars
    ignoring application responses
      click menu bar item 1 of menu bar n
    end ignoring
  end tell
  delay 1
  tell application "System Events" to tell process "Reticle"
    set m to menu 1 of menu bar item 1 of menu bar (count of menu bars)
    if (count of argv) is 1 then
      click menu item (item 1 of argv) of m
    else
      click menu item (item 1 of argv) of m
      delay 0.5
      click menu item (item 2 of argv) of menu 1 of menu item (item 1 of argv) of m
    end if
  end tell
end run
A
}
osascript -e 'tell application "System Events" to tell process "Reticle"
set n to count of menu bars
ignoring application responses
click menu bar item 1 of menu bar n
end ignoring
end tell' 2>&1 | tee -a "$OUT/log.txt"
sleep 2; shot 10-menu
osascript -e 'tell application "System Events" to tell process "Reticle" to get name of every menu item of menu 1 of menu bar item 1 of menu bar (count of menu bars)' 2>&1 | tee -a "$OUT/log.txt"
"$D" key 53; sleep 1
n=11
for item in "Combine Images…" "Split Image…" "Cut Out…" "Beautify Image…" "Convert Video…" "Video Thumbnails…" "File Checksum…"; do
  menu "Tools" "$item"; sleep 2; shot "$n-tool"; n=$((n+1)); "$D" key 13 cmd; sleep 1
done
menu "Settings…"; sleep 3; osascript -e 'tell application "System Events" to tell process "Reticle" to get {name, role description} of UI elements of window 1' 2>&1 | tee -a "$OUT/log.txt"; shot 20-settings
n=21
for tab in Hotkeys "Region Capture" Output Pipeline Regions Masks Workflows General; do
  osascript -e "tell application \"System Events\" to tell process \"Reticle\" to click button \"$tab\" of toolbar 1 of window 1" 2>&1 | tee -a "$OUT/log.txt"
  sleep 1; shot "$n-settings"; n=$((n+1))
done
# ── Edit a small image ──────────────────────────────────────────────────────
"$D" key 13 cmd; "$D" crop "$OUT/01-start.png" /tmp/small.png 300 120 200 140
menu "Open for Editing…"; sleep 3; shot 28-open
printf /tmp/small.png | pbcopy; "$D" key 5 cmd shift; sleep 1; "$D" key 9 cmd; sleep 1; "$D" key 36; sleep 2; "$D" key 36; sleep 3
"$D" drag 480 380 560 440; sleep 1; shot 29-editor; "$D" key 53; sleep 1
menu "Capture History…"; sleep 2; shot 30-history
"$D" key 13 cmd; "$D" key 9 cmd shift; sleep 2; shot 31-clipboard
osascript -e 'tell application "System Events" to tell process "Reticle" to get {name, position, size} of windows' 2>&1 | tee -a "$OUT/log.txt"
menu "Upload" "Uploads…"; sleep 2; shot 32-uploads
menu "Upload" "Show Drop Zone"; sleep 1; shot 33-dropzone
sample Reticle 1 -file "$OUT/sample-end.txt" >/dev/null 2>&1
pgrep -lx Reticle | tee -a "$OUT/log.txt" || log "app: FAIL not running"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | tee -a "$OUT/log.txt"
cp ~/Library/Logs/DiagnosticReports/Reticle* "$OUT/" 2>/dev/null
/usr/bin/log show --last 6m --predicate 'process == "Reticle"' --style compact 2>/dev/null | grep -v "Default " | tail -200 > "$OUT/app-log.txt"
kill $PATTERN; killall Reticle
exit 0
