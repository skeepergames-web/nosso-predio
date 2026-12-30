#!/usr/bin/env bash
# Instala e abre o app no Android simulado, e guarda as telas.
set -x
P=br.com.nossopredio.app
adb install -r app-debug.apk || exit 1
adb logcat -c
adb shell am start -W -n $P/.MainActivity
sleep 15; adb exec-out screencap -p > tela-1.png
toca() { # toca no texto pedido, pela árvore de acessibilidade
  adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb pull /sdcard/u.xml u.xml >/dev/null
  xy=$(python3 -c "import re,sys;s=open('u.xml').read();m=re.search(r'text=\"$1\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',s);print((int(m[1])+int(m[3]))//2,(int(m[2])+int(m[4]))//2) if m else sys.exit('nao achei $1')") && adb shell input tap $xy
}
toca "Entrar"; sleep 3; adb exec-out screencap -p > tela-2.png
adb shell input text "ninguem@exemplo.com"; adb shell input keyevent 61; adb shell input text "inventada1"; adb shell input keyevent 66
sleep 6; adb exec-out screencap -p > tela-3.png
adb shell input keyevent 4; sleep 1; adb shell input keyevent 4; sleep 2; adb exec-out screencap -p > tela-4.png
adb shell am start -W -n $P/.MainActivity; sleep 6; node teste/etiqueta.mjs || echo 'nao rodou' >> leitor.txt
adb shell dumpsys webviewupdate | grep -i "current webview" > registro.txt
adb logcat -d | grep -iE "Capacitor|chromium|FATAL|AndroidRuntime" | tail -80 >> registro.txt
adb shell pidof $P
