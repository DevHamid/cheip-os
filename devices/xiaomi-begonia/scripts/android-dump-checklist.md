# Checklist de volcado: Android 11 stock con root -> begonia-dump/android-stock/

Para Buffy: ejecutar con root tras Magisk (adb/SSH). Un solo pase, salida a
begonia-dump/android-stock/ (fuera de git). Pegar resumen en 11/ESTADO.
El otro agente rellena scripts/driver-comparison-template.md con esto.

## 0. Identidad y arranque
- getprop: ro.boot.*, ro.build.*, ro.product.*, ro.miui.*, ro.hardware
- cat /proc/cmdline ; uname -a ; cat /proc/version
- ls /proc/device-tree/ (model, compatible) y nodo del panel si aparece

## 1. Pantalla / panel / DRM
- dmesg | grep -iE 'panel|drm|lcm|csot|tianma|nt36672|mediatek-drm'
- ls /sys/class/drm/ ; cat /sys/class/drm/*/modes 2>/dev/null
- dumpsys display | head -200

## 2. Tactil (cierra A19 en hardware)
- cat /proc/bus/input/devices ; getevent -lp
- ls -l /dev/input/ ; nodo DT del tactil en /proc/device-tree (size/ejes si existen)
- ls /vendor/firmware/ 2>/dev/null; find /vendor /system -iname '*nt36672*' 2>/dev/null

## 3. Audio
- cat /proc/asound/cards ; ls /vendor/etc/ | grep -i audio
- dumpsys audio | head -150 ; ruta TFA98xx (tfa98xx.cnt, calibracion)

## 4. Infrarrojos (emisor, mando)
- dmesg | grep -iE 'irtx|pwm-ir|ir-transmitter|lirc'
- ls -l /dev/lirc* /dev/rc* /sys/class/rc/ 2>/dev/null; cat /sys/class/rc/rc*/protocols 2>/dev/null
- getprop | grep -i ir ; dumpsys | grep -i -A3 irremote
- localizar APK mando MIUI: find /system /vendor /data -iname '*irremote*' -o -iname '*miremote*' 2>/dev/null
  -> copiar .apk a begonia-dump/android-stock/ SOLO (fuera de git) para REA
- prueba funcional: emitir contra TV/aire con la app de mando

## 5. Camaras y sensores
- dumpsys media.camera | head -250 ; ls /vendor/etc/camera/ 2>/dev/null
- ls /sys/bus/iio/devices/ 2>/dev/null; dumpsys sensorservice | head -120

## 6. Modem / CONNSYS
- dumpsys telephony.registry | head -100 ; getprop | grep -iE 'wifi|bt|ril'
- logcat -d | grep -iE 'wmt|conn|ccci' | head -100

## 7. Kernel stock
- zcat /proc/config.gz > config-stock.txt 2>/dev/null || echo sin-config
- cat /proc/modules ; ls /sys/module/ | head -100
- su -c id  (verifica root antes de empezar)

## 8. HALs para REA (solo a begonia-dump/android-stock/)
- localizar .so/.apk de display/touch/audio/ir en /vendor y /system/priv-app
- copiar SOLO los relevantes; nunca dentro de cheip-os/
