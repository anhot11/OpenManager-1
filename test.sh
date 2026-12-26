#!/bin/bash
# Two versions of the app on the same emulator, in turns: start-up, scrolling, coming back.
PKG=com.y.om; A=$PKG/me.zhanghai.android.files.filelist.FileListActivity; O=out; mkdir -p $O
adb wait-for-device; adb root; sleep 4; adb wait-for-device
adb shell "mkdir -p /sdcard/many && cd /sdcard/many && i=0; while [ \$i -lt 1500 ]; do echo x > f_\$i.txt; i=\$((i+1)); done"
sleep 60
echo "round,version,mode,what,value" > $O/ab.csv
cpu() { adb shell "cat /proc/\$(pidof $PKG)/stat" | tr -d '\r' | sed 's/.*) //' | awk '{print ($12+$13)*10}'; }
put() { echo "$R,$V,$M,$1,$2" >> $O/ab.csv; }
for R in 1 2 3 4; do
  # The order changes each round, so neither version always goes first.
  if [ $((R % 2)) = 1 ]; then L="old new"; else L="new old"; fi
  for V in $L; do
    adb uninstall $PKG >/dev/null 2>&1; adb install -r -g apks/$V.apk >/dev/null
    adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow 2>/dev/null
    adb shell am start -W -n $A >/dev/null; sleep 8
    for M in verify speed; do
      adb shell am force-stop $PKG; adb shell cmd package compile -m $M -f $PKG | tail -1; sleep 4
      for _ in 1 2 3 4 5 6; do
        adb shell am force-stop $PKG; adb logcat -c; sleep 2
        t=$(adb shell am start -W -n $A | tr -d '\r' | awk -F': ' '/TotalTime/{print $2}'); sleep 4
        put cold_ms "$t"; put cpu5s_ms "$(cpu)"
        put init_ms "$(adb logcat -d -s OMStartup | tr -d '\r' | sed -n 's/.*OMStartup: total: \([0-9]*\) ms/\1/p' | tail -1)"
      done
      adb shell am force-stop $PKG
      adb shell am start -W -n $A -a android.intent.action.VIEW --es $PKG.extra.PATH_URI file:///storage/emulated/0/many >/dev/null; sleep 6
      a=$(cpu); for _ in $(seq 8); do adb shell input swipe 300 1700 300 500 120; sleep 0.5; adb shell input swipe 300 500 300 1700 120; sleep 0.5; done
      put scroll_cpu_ms $(( $(cpu) - a ))
      for _ in 1 2 3 4 5; do
        adb shell input keyevent KEYCODE_HOME; sleep 5; a=$(cpu)
        t=$(adb shell am start -W -n $A | tr -d '\r' | awk -F': ' '/TotalTime/{print $2}'); sleep 4
        put back_ms "$t"; put back_cpu_ms $(( $(cpu) - a ))
      done
      adb shell screencap -p /data/local/tmp/s.png; adb pull /data/local/tmp/s.png $O/$V-$M-$R.png >/dev/null 2>&1
    done
  done
done
python3 - <<'P'
import csv, statistics as s, collections
d = collections.defaultdict(list)
for r in csv.DictReader(open('out/ab.csv')):
    if r['value'].lstrip('-').isdigit(): d[r['mode'], r['what'], r['version']].append(int(r['value']))
for m in ('verify', 'speed'):
    for w in ('cold_ms', 'init_ms', 'cpu5s_ms', 'scroll_cpu_ms', 'back_ms', 'back_cpu_ms'):
        o, n = d[m, w, 'old'], d[m, w, 'new']
        if o and n: print(f"{m:7}{w:15} old median {s.median(o):7.0f} (n={len(o)}, {min(o)}-{max(o)})   new median {s.median(n):7.0f} (n={len(n)}, {min(n)}-{max(n)})")
P
exit 0
