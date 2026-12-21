#!/bin/bash
# Essais sur l'émulateur : captures, puis tests automatiques. Les résultats vont dans sortie/.
S=sortie; P=ch.byzoukine.hizb
adb shell settings put global hide_error_dialogs 1; adb shell settings put secure show_first_crash_dialog_dev_option 0; adb shell settings put secure anr_show_background 0; sleep 40; adb logcat -G 8M; adb logcat -c
adb install -r -g android/app/build/outputs/apk/debug/app-debug.apk
adb install -r -g android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell am instrument -w -r -e class $P.Essais $P.test/androidx.test.runner.AndroidJUnitRunner 2>&1 | tee $S/essais.log
adb pull /sdcard/Android/data/$P/files/captures $S/ >/dev/null
adb logcat -d -s Hizb:V Essai:V AndroidRuntime:E ExoPlayerImplInternal:E > $S/logcat.txt
# La version finale, telle qu'elle sera installée sur le téléphone.
adb uninstall $P >/dev/null; adb logcat -c
adb install -r -g $S/Hizb.apk; adb shell monkey -p $P -c android.intent.category.LAUNCHER 1; sleep 12
t(){ adb shell input tap $1 $2; sleep 2; }
t 935 765; t 740 765; t 540 2235; t 540 620; t 540 2235; t 540 2235; sleep 2; adb exec-out screencap -p > $S/final1.png
t 540 1300; sleep 25; adb exec-out screencap -p > $S/final2.png
adb shell am force-stop $P; sleep 2; adb shell monkey -p $P -c android.intent.category.LAUNCHER 1; sleep 8; adb exec-out screencap -p > $S/final3.png
adb logcat -d -s AndroidRuntime:E > $S/final.txt; adb shell pidof $P >> $S/final.txt
exit 0
