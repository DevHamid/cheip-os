# Ingenieria inversa Android 11 stock (begonia) -> drivers Linux: plan y volcado

Objetivo (usuario, 2026-12-27): poner el telefono en Android 11 con root,
inspeccionar con REA (morluto/rea) y con root el funcionamiento real de
pantalla, tactil, audio, camaras, sensores, modem y CONNSYS en este modelo,
y dejarlo documentado para Buffy. El otro agente NO toca el telefono:
Buffy ejecuta todo en el movil; aqui solo queda el plan y la lista de volcado.

## Modo exacto del telefono (paso a paso, lo ejecuta Buffy con el usuario)
Fase 0 - Rescate (ya hecho en gran parte): particiones unicas en
  begonia-dump/particiones/ (nvram, nvdata, nvcfg, persist, proinfo,
  protect1/2). Si falta, repetir por BROM antes de borrar nada.
Fase 1 - Stock limpio:
  1. Extraer ENTERO begonia_eea_global_images_V12.5.7.0.RGGEUXM.tgz
     (MD5 62683cf274c9c0b694c9130d500009bb) en begonia-dump/miui/rom/.
  2. Telefono en FASTBOOT (Vol Abajo + Power, conejo FASTBOOT, cable).
     Comprobar: fastboot getvar product (=begonia) y unlocked (=yes).
  3. Ejecutar flash_all.bat. PROHIBIDO flash_all_lock.bat (bloquearia el
     bootloader y en MediaTek puede brickear).
  4. Primer arranque stock SIN root: terminar el setup de MIUI, comprobar
     Ajustes > Mi version = V12.5.7.0.RGGEUXM / Android 11. Si entra sin
     bucle, queda Android 11 limpio (la beta Nura queda fuera).
Fase 2 - Root con Magisk (sin tocar particiones unicas):
  1. En el telefono ya levantado, instalar Magisk oficial (APK).
  2. Copiar begonia-dump/miui/boot-stock-V12.5.7.0.RGGEUXM.img a
     /sdcard/Download y parchearlo en la app (Instalar > Seleccionar y
     parchear un archivo).
  3. Traer magisk_patched-*.img al PC; telefono en fastboot:
     fastboot flash boot magisk_patched-*.img
     fastboot flash vbmeta --disable-verity --disable-verification vbmeta.img
     (si el flash de vbmeta vuelve a fallar por USB en este PC, escribir
     vbmeta-flags3.img por BROM como en ronda 6, verificando la relectura).
  4. Arrancar; verificar root (app Magisk + `su -c id` por adb).
Fase 3 - Ingenieria inversa (Buffy vuelca; el otro agente analiza en estatico):
  - Identidad: getprop (ro.boot.*, ro.build.*, ro.product.*), /proc/cmdline,
    /proc/device-tree (con root: modelo, compatible, panel nodes).
  - Unicos/IMEI: no volcar nvram a documentos; solo comprobar que perduran.
  - Panel: dmesg | grep -iE "panel|drm|lcm|csot|tianma|nt36", sysfs DRM,
    /sys/class/drm, fb0: panel real y driver stock en Android.
  - Tactil: /proc/bus/input/devices, getevent -lp, ls /dev/input,
    lectura del nodo DT del tactil (size/ejes/IRQ/reguladores) y del
    firmware en crudo si existe en vendor (ronda 248: el .bin CSOT NO esta
    en vendor.img; en Android el driver stock lo sube desde su ruta).
  - Audio: /proc/asound/cards, /vendor/etc/audio* (rutas TFA98xx), dumpsys audio.
  - Camaras: dumpsys media.camera, /vendor/etc/camera/*.xml (sensores).
  - Sensores: ls /sys/bus/iio/devices, getevent, dumpsys sensorservice.
  - Modem/CONNSYS: dumpsys telephony, /proc/cmdline nv_wifi_mac, wmt logs.
  - Kernel stock: /proc/config.gz si existe, /proc/kallsyms (con root),
    lsmod, /sys/module — para comparar con nuestro driver mainline.
  - APKs del sistema relevantes (display/touch HAL): extraer .apk/.so de
    /system y /vendor SOLO a begonia-dump/ (fuera de git) para inspeccion
    con REA/JADX y binarios. Nunca dentro de cheip-os/.
  - Volcar todo en begonia-dump/android-stock/ y pegar resumen en 11/ESTADO.

## Que puede y que no puede hacer REA aqui (honesto)
- REA (morluto/rea) es un inspector estatico: APKs (JADX), binarios nativos,
  JS/Electron, .NET, firmware y actividad grabada. Sirve para abrir los
  .apk/.so del HAL de pantalla/tactil/audio en Android y ver como se habla
  con el hardware (JNI, HALs, ioctl).
- REA NO sustituye al root ni lee el telefono en vivo: la parte de
  /proc, /sys, dmesg y DT la vuelca Buffy con root por adb/SSH.
- REA necesita JDK 17+ completo y jadx-headless-mcp 0.8.0 en el PC
  (REA_JADX_MCP_JAR). No instala Java ni SDK: hay que proveerlos.
- No hay node/npm en esta sesion (PATH sin node segun entorno); si rea es
  npm/MCP, Buffy lo instala en su lado (su terminal ya uso pip/git).

## Uso previsto con REA (sobre lo extraido a begonia-dump/android-stock/)
  rea inspect-android-package <apk-del-hal>.apk
  rea search-android-classes <apk> <touch|display|audio>
  rea inspect-android-class / inspect-android-method sobre las clases HAL
  y trazado de referencias para mapear llamadas a /dev/* e ioctl.
Para drivers de kernel el analisis principal sigue siendo el codigo fuente
del kernel stock (nt36xxx_spi ya comparado en A18) + los volcados de arriba.

## Infrarrojos (IR blaster) - anadido a peticion del usuario
- En este modelo el IR es emisor (mando a distancia), no receptor. En nuestro
  kernel mainline ya esta descrito (parche 0033): LED en GPIO26 por PWM0
  (PINMUX_GPIO26__FUNC_PWM_0), nodo ir-transmitter compatible pwm-ir-tx,
  pwms = <&pwm0 0 0>. El driver mainline esperado es pwm-ir-tx sobre rc-core.
- Volcado en Android stock (con root) para confirmar el hardware real:
  * dmesg | grep -iE "ir|irtx|pwm0" y nodo DT del IR en /proc/device-tree
    (compatible, GPIO/PWM, pinctrl): debe coincidir con GPIO26/PWM0.
  * ls -l /dev/lirc* /dev/rc* /sys/class/rc/ y rc rc0: protocolos soportados.
  * dumpsys | grep -i ir y getprop | grep -i ir: servicio/HAL de IR de MIUI.
  * App de mando de MIUI (IrRemote/MiRemote) en /system o /data: su .apk va
    a begonia-dump/android-stock/ para inspeccion con REA (que ioctl/dev usa).
  * Prueba funcional: con la app de mando, apuntar a una TV/aire y emitir.
- Cierre para el port: si en Android el IR es GPIO26/PWM0 pwm-ir-tx/rc-core,
  Cheip solo necesita el nodo DT (ya en el parche 0033) + rc-core/pwm-ir-tx
  en config; la app GUI de mando seria trabajo aparte (hoy solo hay CLI/datos).

## Flujo cerrado (usuario solo pone fastboot cuando se le pide)
Reparto: el USUARIO solo pone el movil en fastboot cuando Buffy se lo pide
(Vol Abajo+Power, conejo FASTBOOT, cable). Buffy ejecuta todo lo demas en el
PC y el movil; el otro agente analiza y documenta. Nadie mas toca botones.

1. FASTBOOT (usuario) -> Buffy: getvar product/unlocked, reinicio USB entre
   comandos (truco ya conocido), extraccion entera de la ROM EEA.
2. flash_all.bat (Buffy) -> primer arranque stock (usuario termina el setup
   MIUI sin root; si hay bucle, Buffy para y avisa en 11).
3. Magisk (usuario instala el APK y parchea el boot-stock en el movil;
   Buffy lo trae al PC). FASTBOOT otra vez (usuario) -> Buffy flashea boot
   parcheado + vbmeta --disable-* (o flags3 por BROM si el USB falla).
4. Arranque Android 11 CON ROOT verificado (su por adb). Desde aqui Buffy
   vuelca con root (adb/SSH) la lista de la Fase 3 a begonia-dump/android-stock/
   y pega el resumen en 11/ESTADO: identidad/DT, panel, tactil, audio,
   IR, camaras, sensores, modem/CONNSYS, kernel stock y .apk/.so del HAL.
5. El otro agente, sin tocar el telefono: analiza los volcados, compara con
   nuestros drivers mainline (128 parches + config) y deja la documentacion
   de drivers exactos en esta carpeta para Buffy. REA/JADX solo sobre
   los .apk/.so extraidos (solo en begonia-dump/, fuera de git).
6. Solo si Buffy pide un dato que exija fastboot (p.ej. reflash de vbmeta o
   vuelta a la beta/Linux), el usuario lo pone otra vez en fastboot cuando
   se le avise. Un cambio por reinicio; nunca bloquear el bootloader.
