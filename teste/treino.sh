#!/usr/bin/env bash
P=br.com.nossopredio.app
adb install -r app-debug.apk || exit 1
adb shell setprop log.tag.Capacitor S
adb shell am start -W -n $P/.MainActivity; sleep 15
node teste/treino.mjs lote || { adb shell am start -W -n $P/.MainActivity; sleep 8; node teste/treino.mjs lote; }
