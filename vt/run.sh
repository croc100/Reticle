#!/bin/bash
set -uo pipefail
V=/tmp/vt; rm -rf $V; mkdir -p $V/out $V/sftp smoke-out; OUT=$PWD/smoke-out; ID=io.reticle.app; FAILED=0
clang -fobjc-arc -framework AppKit vt/vdisplay.m -o $V/vdisplay & swiftc -O vt/stage.swift -o $V/stage & swiftc -O vt/judge.swift -o $V/judge & swiftc -O scripts/smoke/driver.swift -o $V/driver & wait
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do for s in ScreenCapture Accessibility PostEvent ListenEvent Microphone; do
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('kTCCService$s','$ID',0,2,4,1,'UNUSED',0);" 2>/dev/null; done; done; sudo killall tccd 2>/dev/null
defaults write $ID onboardingCompleted -bool true; defaults write $ID SUEnableAutomaticChecks -bool false; defaults write $ID SUHasLaunchedBefore -bool true
do_() { rm -f $V/done; echo "$*" > $V/command; for i in $(seq 1 ${T:-240}); do [ -e $V/done ] && return; sleep 0.5; done; echo "  FAIL no answer: $*"; FAILED=1; }
judge() { $V/judge "$@" || FAILED=1; }
open build/Reticle.app; sleep 6; $V/driver info
SZ=$($V/driver info | sed -E 's/.*\(0\.0, 0\.0, ([0-9]+)\.0, ([0-9]+)\.0\) x([0-9]).*/\1 \2 \3/'); set -- $SZ; W=$1 H=$2 MS=$3
MAIN=$(swift -e 'import CoreGraphics; print(CGMainDisplayID())')
# macOS asks once more with a dialog of its own: allow it before anything is judged.
for i in 1 2 3; do T=30 do_ display warm $MAIN; $V/driver click $((W/2)) $((H*367/768)); sleep 2; done; screencapture -x $OUT/after-warm.png

echo "== SCROLL"; $V/stage page & SP=$!; sleep 4; do_ scroll scroll-full; judge scroll $V/out/scroll-full $MS full
( sleep 5; $V/driver key 53 ) & do_ scroll scroll-esc; judge scroll $V/out/scroll-esc $MS part
$V/stage cover & CP=$!; sleep 2; do_ scroll scroll-covered; judge scroll $V/out/scroll-covered $MS full; kill $SP $CP

echo "== UPLOADS"; $V/stage pattern & PP=$!; sleep 2
export MINIO_ROOT_USER=vtuser MINIO_ROOT_PASSWORD=vtpassword; minio server $V/s3 > $V/minio.log 2>&1 & python3 vt/server.py > $V/http.log 2>&1 &
ssh-keygen -q -t ed25519 -N '' -f $V/key; ssh-keygen -q -t ed25519 -N '' -f $V/host; cp $V/key.pub $V/auth; chmod 600 $V/auth
ssh-keygen -lf $V/host.pub | awk '{print $2}' > $V/fingerprint
printf 'Port 2222\nListenAddress 127.0.0.1\nListenAddress ::1\nHostKey %s/host\nAuthorizedKeysFile %s/auth\nStrictModes no\nUsePAM no\nPidFile none\nSubsystem sftp internal-sftp\n' $V $V > $V/sshd; /usr/sbin/sshd -D -e -f $V/sshd > $V/sshd.log 2>&1 &
sleep 4; mc alias set vt http://localhost:9000 vtuser vtpassword >/dev/null; mc mb vt/shots
do_ upload up; SAVED=$(find $V/out/up -name '*.png' | head -1); KEY=$(mc ls -r --json vt/shots | python3 -c 'import sys,json; print(next((json.loads(l)["key"] for l in sys.stdin),""))'); echo "  s3 key: $KEY"
[ -n "$KEY" ] && mc cp -q "vt/shots/$KEY" $V/s3.png >/dev/null; cp $V/sftp/*.png $V/sftp.png 2>/dev/null
for k in s3 http sftp; do if [ -s $V/$k.png ] && $V/driver compare $V/$k.png "$SAVED" | tr '\n' ' ' | grep "difference 0.0 PASS"; then echo "  PASS $k: same picture as the saved file"; else echo "  FAIL $k"; FAILED=1; fi; done; kill $PP

echo "== SOUND"
python3 -c "
import wave,math,struct
w=wave.open('$V/tone.wav','wb');w.setparams((1,2,48000,0,'NONE',''));w.writeframes(b''.join(struct.pack('<h',int(16000*math.sin(2*math.pi*1000*i/48000))) for i in range(48000*60)))"
SwitchAudioSource -a; SwitchAudioSource -t output -s "BlackHole 2ch"; SwitchAudioSource -t input -s "BlackHole 2ch"; osascript -e 'set volume output volume 100' 2>/dev/null
$V/stage pattern & PP=$!; afplay $V/tone.wav & AP=$!; sleep 2
do_ record rec-system system screen; judge media "$(find $V/out/rec-system -name '*.mp4' | head -1)" tone
do_ record rec-region system region; judge media "$(find $V/out/rec-region -name '*.mp4' | head -1)" tone
do_ record rec-mic microphone screen; screencapture -x $OUT/mic.png; judge media "$(find $V/out/rec-mic -name '*.mp4' | head -1)" tone; kill $AP $PP

for SIDE in left above; do echo "== DISPLAYS: 2x display $SIDE of a ${MS}x main"
  $V/vdisplay $SIDE > $V/vd.log 2>&1 & VP=$!; sleep 6; cat $V/vd.log; $V/driver info
  B=$(sed -nE 's/.*id=([0-9]+) bounds=(-?[0-9]+),(-?[0-9]+).*/\1 \2 \3/p' $V/vd.log); [ -n "$B" ] || { echo "  FAIL no virtual display"; FAILED=1; kill $VP; continue; }; set -- $B; VID=$1 X=$2 Y=$3
  $V/stage pattern & PP=$!; sleep 3; AX=$((X+120)) AY=$((Y+90)); OY=$((Y<0?Y:0)); OX=$((X<0?X:0))
  for m in plain masked; do if [ $m = masked ]; then do_ masks $AX $AY 60 60; else do_ masks; fi
    do_ display $SIDE-display-$m $VID; do_ region $SIDE-region-$m $((AX+37)) $((AY+17)) 650 310; do_ display $SIDE-main-$m $MAIN; do_ all $SIDE-all-$m; done
  cd $V/out; judge masks $SIDE-display $X $Y 2 $AX $AY; judge masks $SIDE-region $((AX+37)) $((AY+17)) 2 $AX $AY; judge masks $SIDE-main 0 0 $MS 60 60; judge masks $SIDE-all $OX $OY 2 $AX $AY; echo "  main display inside All Screens:"; judge masks $SIDE-all $OX $OY 2 60 60; cd - >/dev/null
  do_ masks; kill $PP $VP; sleep 3
done
echo "== HOOK LOG"; cat $V/hook.log; for l in minio http sshd; do echo "-- $l"; tail -4 $V/$l.log; done
cp -R $V/out $OUT/; pgrep -lx Reticle || { echo "FAIL Reticle is not running"; FAILED=1; }
kill $(jobs -p) 2>/dev/null; killall Reticle minio 2>/dev/null; echo "RESULT failed=$FAILED"; exit $FAILED
