#!/usr/bin/env bash
# The three requests of the group: downloads in the background (cancelling), dual app storage and the apps header.
set -u
PKG=com.y.om; N=me.zhanghai.android.files; MAIN=$PKG/$N.filelist.FileListActivity
mkdir -p out; FAILED=0
pass() { echo "PASS  $*"; }; fail() { echo "FAIL  $*"; FAILED=1; }
shot() { adb exec-out screencap -p > "out/$1.png"; }
# A window that changes all the time can make the dump fail: never read the one before.
ui() { for _ in 1 2 3; do adb shell 'rm -f /data/local/tmp/ui.xml; uiautomator dump /data/local/tmp/ui.xml' >/dev/null 2>&1; adb shell cat /data/local/tmp/ui.xml 2>/dev/null | grep -a "<node" && return; done; }
pos() { ui | python3 -c '
import re,sys,html
for n in re.findall(r"<node [^>]*>", sys.stdin.read()):
    if re.search(r" (?:text|content-desc)=\"(?i:%s)\"" % sys.argv[1], html.unescape(n)):
        a,b,c,d=map(int,re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"",n).groups()); print((a+c)//2,(b+d)//2); break
' "$1"; }
retry() { local p; for _ in $(seq 1 ${2:-8}); do p=$(pos "$1"); [ -n "$p" ] && { adb shell input tap $p; return; }; sleep 2; done; return 1; }
wait_for() { for _ in $(seq 1 ${2:-8}); do [ -n "$(pos "$1")" ] && return; sleep 2; done; return 1; }
demo() { adb shell am broadcast -a $N.action.DEMO --es action "$1" >/dev/null; }
bounds() { ui | python3 -c '
import re,sys
for n in re.findall(r"<node [^>]*>", sys.stdin.read()):
    if ":id/%s\"" % sys.argv[1] in n: print(*re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"",n).groups()); break
' "$1"; }
adb root; adb wait-for-device; sleep 3
SDK=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
adb install -r -t apk-to-test/old.apk >/dev/null || fail install
for p in READ_EXTERNAL_STORAGE WRITE_EXTERNAL_STORAGE POST_NOTIFICATIONS; do adb shell pm grant $PKG android.permission.$p >/dev/null 2>&1; done
adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow
adb shell run-as $PKG mkdir -p files; adb shell run-as $PKG touch files/om_update_slow

if [ "${UPDATE:-1}" = 1 ]; then
echo "=== Update in the background and cancelled from its notification (API $SDK) ==="
adb shell am start -W -n $MAIN >/dev/null 2>&1
if retry "Download & Install" 40; then
    wait_for "In background" 10; shot "update-1-window"
    # Back is the same as the button.
    adb shell input keyevent BACK; sleep 3; shot "update-2-background"
    [ -z "$(pos 'Downloading update…')" ] && pass "Back leaves the download in the background" || fail "the window does not close"
    TMP=$(adb shell 'find /sdcard/OM2 /data/data/com.y.om /sdcard/Android/data/com.y.om -name "OpenManager*.apk.tmp" 2>/dev/null' | tr -d '\r' | head -1)
    a=$(adb shell stat -c %s "$TMP" | tr -d '\r'); sleep 3; b=$(adb shell stat -c %s "$TMP" | tr -d '\r')
    [ "${b:-0}" -gt "${a:-0}" ] && pass "it goes on: $a -> $b bytes" || fail "it stopped ($TMP $a $b)"
    adb shell dumpsys notification --noredact | tr -d '\r' > out/notifications.txt
    adb shell am start -W -n $PKG/$N.about.AboutActivity >/dev/null 2>&1; sleep 2
    retry "Check for updates.*" 6; sleep 3; shot "update-3-again"
    [ -n "$(pos 'Downloading update…')" ] && pass "Check for updates shows the window again" || fail "the window does not come back"
    adb shell input keyevent BACK; sleep 1
    adb shell cmd statusbar expand-notifications; sleep 3; shot "update-4-notification"
    adb shell cmd statusbar collapse; sleep 1
    adb shell am startservice -n $PKG/$N.update.UpdateDownloadService -a $N.update.action.CANCEL_DOWNLOAD >/dev/null; sleep 4
    adb shell "[ -e '$TMP' ]" && fail "the partial file was left" || pass "cancelled: without the partial file"
    adb shell dumpsys activity services $PKG | grep -q UpdateDownloadService && fail "the service goes on" || pass "cancelled: the service ended"
else shot update-0-nodialog; fail "no update dialog"; fi
fi
adb shell am force-stop $PKG; sleep 1

echo "=== Dual app storage ==="
adb shell 'mkdir -p /data/media/999/DualFolder && echo hi > /data/media/999/DualFolder/dual.txt && chown -R 1023:1023 /data/media/999 && chmod -R 775 /data/media/999'
enable() { # opens the settings and turns it on or off
    adb shell am force-stop $PKG; sleep 1
    adb shell am start -W -n $PKG/$N.settings.SettingsActivity >/dev/null 2>&1; sleep 3
    for _ in $(seq 1 30); do
        [ -n "$(pos 'Show dual app storage')" ] && break
        adb shell input swipe 540 1700 540 800 400; sleep 1
    done
    retry "Show dual app storage" 2 || { shot dual-nosetting; fail "the setting is not there"; return; }
    sleep 1; shot "$1"; sleep 4
}
adb shell am start -W -n $MAIN >/dev/null 2>&1; sleep 6; demo drawer; sleep 3; shot dual-0-off
[ -z "$(pos 'Dual app storage.*')" ] && pass "off by default" || fail "shown without the setting"
adb shell am force-stop $PKG
enable dual-1-noroot
adb shell am start -W -n $MAIN >/dev/null 2>&1; sleep 5; demo drawer; sleep 4; shot dual-2-noroot-drawer
echo "      without root: $([ -n "$(pos 'Dual app storage.*')" ] && echo listed || echo 'not listed (this Android does not let it)')"
enable dual-off-again
adb shell setenforce 0
adb push su /data/local/tmp/omsu >/dev/null
cat > root.sh <<'R'
mount -t tmpfs -o mode=755 tmpfs /system/xbin && cp /data/local/tmp/omsu /system/xbin/su && chmod 755 /system/xbin/su
R
adb push root.sh /data/local/tmp/root.sh >/dev/null
adb shell sh /data/local/tmp/root.sh
adb shell 'for p in 1 $(pidof zygote64) $(pidof zygote); do nsenter -t $p -m -- /system/bin/sh /data/local/tmp/root.sh; done'
adb shell '/system/xbin/su --daemon >/data/local/tmp/su.log 2>&1 </dev/null &'; sleep 2
adb shell am force-stop $PKG; sleep 1
enable dual-3-root
adb shell am start -W -n $MAIN >/dev/null 2>&1; sleep 6; demo drawer; sleep 5; shot dual-4-drawer
if retry "Dual app storage \(999\)" 5; then
    pass "with root it is in the side menu"
    wait_for "DualFolder" 10 && pass "and it opens" || fail "it does not open"
    shot dual-5-open
    retry "DualFolder" 2; wait_for "dual.txt" 6 && pass "and its folders" || fail "its folders do not open"
    adb shell input keyevent BACK; sleep 2; adb shell input keyevent BACK; sleep 2; shot dual-6-back
    [ -n "$(pos DualFolder)" ] && pass "Back stops at its top" || fail "Back left the storage"
else fail "with root it is not in the side menu"; fi
adb shell am force-stop $PKG

echo "=== Header of Applications ==="
bar=$(adb shell dumpsys window | tr -d '\r' | grep -oE "(statusBars|ITYPE_STATUS_BAR)[^\n]*frame=\[0,0\]\[[0-9]+,[0-9]+\]" | head -1 | grep -oE "[0-9]+\]$" | tr -d ']')
[ -z "$bar" ] && bar=$(adb shell dumpsys window displays | tr -d '\r' | grep -oE "mStable=\[0,[0-9]+\]" | head -1 | grep -oE "[0-9]+\]" | tr -d ']')
echo "      real status bar: ${bar:-?} px"
for s in "apps appmanager.InstalledAppsActivity" "running appmanager.running.RunningAppsActivity"; do
    set -- $s; adb shell am force-stop $PKG; adb shell am start -W -n $PKG/$N.$2 >/dev/null 2>&1; sleep 6; shot "header-$1"
    set -- $1 $(bounds toolbar) ; echo "      $1 toolbar: ${*:2}; tabs: $(bounds tabLayout)"
    [ -n "${3:-}" ] || fail "$1: no toolbar"; [ -n "$bar" ] || fail "status bar height unknown"; { [ "$3" = "$bar" ] && pass "$1: no empty strip above the title" || fail "$1: title bar at $3 and the status bar ends at $bar"; }
done
adb shell am force-stop $PKG; adb shell am start -W -n $PKG/$N.appmanager.InstalledAppsActivity >/dev/null 2>&1; sleep 6
shot header-apps2; p=$(pos OpenManager); adb shell input swipe $p $p 900; sleep 2; shot header-selection
adb logcat -d | grep -aE "FATAL EXCEPTION" -A 12 | tee out/fatal.txt | head -30
grep -q "Process: $PKG" out/fatal.txt && fail "the app crashed"
[ $FAILED = 0 ] && echo "RESULT: ALL PASSED" || { echo "RESULT: FAILED"; exit 1; }
