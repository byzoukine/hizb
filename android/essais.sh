#!/bin/bash
# Essais sur l'émulateur : captures, puis tests automatiques. Les résultats vont dans sortie/.
S=sortie; P=ch.byzoukine.hizb
adb shell settings put global hide_error_dialogs 1; adb shell settings put secure show_first_crash_dialog_dev_option 0; adb shell settings put secure anr_show_background 0; sleep 40; adb logcat -G 8M; adb logcat -c
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
adb install -r android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell am instrument -w -r -e class $P.Essais $P.test/androidx.test.runner.AndroidJUnitRunner 2>&1 | tee $S/essais.log
adb pull /sdcard/Android/data/$P/files/captures $S/ >/dev/null
adb logcat -d -s Hizb:V Essai:V AndroidRuntime:E ExoPlayerImplInternal:E > $S/logcat.txt
# La version finale, telle qu'elle sera installée sur le téléphone.
adb uninstall $P >/dev/null; adb logcat -c
adb install -r $S/Hizb.apk; adb shell monkey -p $P -c android.intent.category.LAUNCHER 1; sleep 12
adb exec-out screencap -p > $S/final.png
adb logcat -d -s AndroidRuntime:E > $S/final.txt; adb shell pidof $P >> $S/final.txt
exit 0
