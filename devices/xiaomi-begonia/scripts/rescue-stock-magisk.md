# Runbook (Buffy): rescate del bucle + Android 11 stock + Magisk (begonia)

Generado por el otro agente tras el aviso de bucle de reinicio. El otro agente NO toca el telefono: todo lo de fastboot/adb/mtkclient lo ejecuta Buffy con el usuario (Vol Abajo + Power para fastboot).

## 0. Rescate ANTES de borrar (flash_all borra expdb y metadata)
- En fastboot, volcado solo lectura de pstore y expdb (mtkclient o herramienta equivalente) a begonia-dump/rescate-bucle/.
- Anotar que vbmeta quedo escrito tras el fallo USB 22.
- Si Linux habia montado userdata alguna vez, rescatar tambien /var/lib/pstore-archive/, journal -b -1 y /var/log/cheip-shell.log.

## 1. Stock Android 11 (MIUI 12.5.7.0.RGGEUXM EEA)
- ROM: begonia-dump/miui/begonia_eea_global_images_V12.5.7.0.RGGEUXM.tgz (MD5 62683cf274c9c0b694c9130d500009bb).
- Extraer el tgz entero; ejecutar flash_all.bat. PROHIBIDO flash_all_lock.bat.
- Primer arranque SIN root hasta terminar el setup inicial de MIUI. Si no reinicia en bucle, el fallo era userdata/vbmeta de la beta.
- Nunca tocar: nvram, nvdata, nvcfg, persist, proinfo, protect1, protect2.

## 2. Magisk root
- boot de stock listo: begonia-dump/miui/boot-stock-V12.5.7.0.RGGEUXM.img (SHA256 db99c26ea9b6805def733579988473b1b8345def9abfe27ab20a0a232877a431).
- Instalar Magisk oficial en el telefono ya levantado; copiar ese boot.img a /sdcard/Download; en la app: Instalar > Seleccionar y parchear un archivo.
- Traer magisk_patched-*.img al PC y flashear en fastboot: flash boot <patched> y flash vbmeta --disable-verity --disable-verification <vbmeta.img de stock> (o vbmeta-flags3.img si el USB vuelve a fallar igual que con la beta).
- Verificar root (app Magisk + su por adb). Si con parcheado vuelve el bucle y sin el no: reflashear boot stock y repetir el parcheo.

## 3. Leer registros (objetivo)
- Como root: cat /sys/fs/pstore/* y /proc/last_kmsg si existen; sumar el expdb/pstore de la fase 0.
- dmesg completo: grep -i -E "panel|nt36|csot|tianma|novatek" -> panel real (cierra A15).
- getprop ro.boot.* , ro.build.version.* y /proc/cmdline.
- Pegar todo en 11 y ESTADO.md para que el otro agente cierre A15/B4 y ajuste device.json solo con evidencia.
## Comprobacion tras flash_all (A16)
- Arranca MIUI hasta escritorio/setup sin bucle; `fastboot getvar unlocked` sigue yes (nunca _lock).
- Ajustes > Mi version: V12.5.7.0.RGGEUXM, Android 11. Red/WiFi/datos: sin tocar nvram/nvdata queda IMEI/MAC.
- Si reinicia en bucle tras stock limpio: sospecha hardware/bootloader, guardar logs con Buffy antes de mas flasheos.
## Escribir vbmeta cuando fastboot falla en este PC (verificado 2026-12-27, ronda 6 de Buffy)
- Sintoma: `fastboot flash vbmeta` (r37 y r34, con `--disable-verity --disable-verification` o plano) reinicia el bootloader; vuelve a fastboot tras 2-4 min y el vbmeta nunca queda escrito.
- Via que funciono: BROM con mtkclient (admin + UsbDk), en una sola conexion (`mtk.py script brom-script.txt`): primero leer respaldo de vbmeta (8 MB), despues escribir vbmeta-flags3.img, despues reset.
- Verificar siempre la relectura: primeros 4096 bytes iguales al flags3 (`Flags: 3`, `Algorithm: NONE`, `avbtool info_image`) y el resto de la particion a cero.
- Respaldar antes de escribir nada: nvram, nvdata, nvcfg, persist, proinfo, protect1, protect2 (ya en begonia-dump/particiones/).
- Entrar en BROM en este movil: desde apagado, Volumen Arriba + Volumen Abajo y conectar el cable (o Volumen Arriba + Power); la pantalla queda negra. Tras un `fastboot reboot` el puerto MediaTek (0E8D:0003/2001) asoma unos segundos: ese es el momento de conectar.
