#!/bin/bash
# Opens and closes the screens of the app, dumps its memory and lists what is still held.
PKG=com.y.om; P=me.zhanghai.android.files; O=out; mkdir -p $O
adb wait-for-device; adb root; sleep 4; adb wait-for-device
adb install -r -g apks/*.apk
adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow
adb shell rm -rf /sdcard/T; adb push files /sdcard/T >/dev/null
adb shell settings put secure show_ime_with_hard_keyboard 1
top() { adb shell dumpsys activity activities | grep -m1 -E "mResumedActivity|topResumedActivity|ResumedActivity:" | grep -o "[A-Za-z]*Activity " | tail -1; }
files() { adb shell am start -W -n $PKG/$P.filelist.FileListActivity >/dev/null; sleep 3; }
visit() { # <class> [file] [seconds]
    local a=(); [ -n "$2" ] && a=(--es $PKG.extra.PATH_URI "file:///storage/emulated/0/T/$2")
    adb shell am start -W -n $PKG/$P.$1 "${a[@]}" >/dev/null; sleep ${3:-3}
    echo "visited $1 -> $(top)" | tee -a $O/visits.txt
    adb shell screencap -p /data/local/tmp/s.png; adb pull /data/local/tmp/s.png $O/$(echo $1-$2 | tr './' '__').png >/dev/null 2>&1
    for _ in 1 2 3; do adb shell input keyevent KEYCODE_BACK; sleep 1.5; case "$(top)" in *FileList*) return;; esac; done
    echo "  still at $(top)" | tee -a $O/visits.txt; files
}
dump() { # <name>
    sleep 6; adb shell dumpsys meminfo $PKG > $O/meminfo_$1.txt
    grep -E "Java Heap|TOTAL PSS|Views:|Activities:" $O/meminfo_$1.txt | sed "s/^/$1 /" | tee -a $O/visits.txt
    adb shell am dumpheap -g $PKG /data/local/tmp/$1.hprof 2>&1; sleep 15
    adb pull /data/local/tmp/$1.hprof . >/dev/null; adb shell rm /data/local/tmp/$1.hprof; ls -l $1.hprof
}
fresh() { adb shell am force-stop $PKG; adb logcat -c; files; }

fresh; visit viewer.text.TextEditorActivity big.txt 8; dump text_big
fresh; visit viewer.text.TextEditorActivity small.kt 4; visit about.AboutActivity; dump text_then_about
fresh; for i in 1 2 3; do visit viewer.dex.DexEditorActivity classes.dex 8; done; dump dex
fresh; for i in 1 2 3; do visit viewer.hex.HexEditorActivity big.bin; done; dump hex
fresh
visit viewer.arsc.ArscEditorActivity resources.arsc 8
visit viewer.image.ImageViewerActivity pic.png
visit viewer.video.VideoPlayerActivity song.wav
visit viewer.audio.AudioPlayerActivity song.wav
visit viewer.sqlite.SqliteViewerActivity data.db
visit viewer.pdf.PdfViewerActivity doc.pdf 5
visit viewer.html.HtmlViewerActivity page.html 5
visit viewer.docx.DocxViewerActivity doc.docx 5
dump viewers
fresh
for a in terminal.TerminalActivity terminal.remote.ConnectionsActivity settings.SettingsActivity appmanager.InstalledAppsActivity appmanager.AppBackupsActivity appmanager.detections.DetectionsActivity appmanager.running.RunningAppsActivity vault.VaultActivity ftpserver.FtpServerActivity storage.StorageListActivity proxycheck.ProxyCheckActivity extensions.OmStoreActivity webaccess.WebAccessActivity usb.UsbToolsActivity storage.EditFtpServerActivity storage.EditSftpServerActivity storage.EditWebDavServerActivity; do visit $a; done
dump tools
adb logcat -d | grep -E "FATAL|ANR in|OutOfMemory" | tee $O/crashes.txt
for n in text_big text_then_about dex hex viewers tools; do
    timeout 600 shark-cli-2.14/bin/shark-cli --hprof $n.hprof analyze > $O/leaks_$n.txt 2>&1; tail -5 $O/leaks_$n.txt
done
exit 0
