# Progreso del port de Cheip OS al Galaxy Tab S3

Tabla de seguimiento del port. Solo cuenta lo probado en un SM-T825 real.

## Dispositivo

- Tablet: Samsung Galaxy Tab S3 SM-T825 LTE (ranura SIM), codename `gts3llte` (Android) / `samsung-gts3lwifi` (postmarketOS).
- SoC: Qualcomm MSM8996 (Snapdragon 820), 4 GB RAM, pantalla 2048x1536, Adreno 530.
- CSC PHE, build T825XXU3CTD1. Bootloader desbloqueado (`LOCK(NONE)`).
- Base usada: `wh1ter0z3/gts3lwifi-mainline`, kernel Linux 7.3.1.

## Lo que se intento

1. Activar WSL2 en el PC (HP EliteBook 840 G8, Windows 11) e instalar Ubuntu 24.04.
   Fallo inicial: "la virtualizacion no esta habilitada". Causa real: Windows Update
   aplazaba operaciones CBS pendientes. Se resolvio reinstalando actualizaciones y
   reiniciando con "Reiniciar ahora" de Windows Update.
2. Configurar pmbootstrap 3.13.1 en WSL2. Paquetes del Tab S3 superpuestos desde
   `gts3lwifi-mainline/pmaports/`. Se borro la copia duplicada de
   `linux-postmarketos-qcom-msm8996` porque pmbootstrap exige un solo paquete.
3. Compilar el kernel. Bloqueo temporal por Alpine edge (Python 3.14 vs 3.15 en
   `py3-ply`/`libssc`). Se resolvio recompilando `libssc` sin dependencias Python
   y renovando el indice de Alpine. Kernel compilado OK:
   `linux-postmarketos-qcom-msm8996-7.3.1-r33.apk` (32 MB).
4. Compilar `device-samsung-gts3lwifi`, `soc-qcom-msm8996`, `iio-sensor-proxy`,
   `gnss-share`, `libssc`. OK.
5. Generar imagen OpenRC de consola (`pmbootstrap install --password cheip`). OK,
   912 MB. Sin probar en la tablet en ese momento.
6. Integrar CheipOS 0.6.46: copiar el port a `devices/samsung-gts3lwifi/`,
   `device_check.py` OK, checksum OK, `pmaports-cheip.sh` OK (`ui=cheip`).
7. Recompilar `py3-pycryptodomex` y `yt-dlp` para Python 3.15. OK.
8. Compilar `cheip-shell` (Rust) y `postmarketos-ui-cheip`. Build OK 12:17Z.
9. Generar imagen CheipOS (`pmbootstrap install --no-fde`, OpenRC). Exportada a
   `~/CheipOS/imagenes-cheip/`: `boot.img` (25 MB), `samsung-gts3lwifi.img`
   (1,66 GB). Sin probar en la tablet en ese momento.
10. Flashear lk2nd y la imagen OpenRC de consola en la tablet (WSL + usbipd).
    Primer arranque Linux OK. Kernel 7.3.1, OpenRC todo `started`, SSH 172.16.42.1 OK.
11. Volver a stock OK. Root con Magisk v31.1 preparado pero bloqueado por
    VaultKeeper (bootloader relockea tras wipe con CSC).
12. Probar CheipOS en la tablet (SM-T825). Arranca al shell en GPU a 2048x1536.
    Ajustes de rendimiento aplicados en la tablet y portados al paquete.
13. Camara borrosa y microfono: causa identificada (libcamera sin IPA para
    imx258/s5k5e3; PipeWire user-mode no arrancaba). Se agregaron IPA yaml
    minimos y un initd `gts3-audio-user`.

## Lo que fallo o quedo bloqueado

- Firmware `venus` (-2) y `slpi`/`adsp` mdt (-2) al primer intento. Se resuelve
  en el siguiente arranque cuando `gts3-firmware` copia los archivos.
- Wi-Fi sin `board-2.bin` al primer intento; se resuelve con `gts3-firmware`.
- `libcamera`/`iio-sensor-proxy` fallaron al instalar dependencias por Python 3.14
  vs 3.15 (resuelto).
- La tablet perdio la conexion USB durante las pruebas de camara/microfono. Quedo
  pendiente reconectar para probar microfono y verificar camara.
- Magisk root bloqueado por VaultKeeper tras wipe con CSC.
- Modem LTE apagado/experimental en upstream; no probado.

## Lo que queda por hacer

- Probar microfono (grabacion) una vez reconectada la tablet.
- Verificar camara tras agregar IPA yaml (actualmente times out en el bus CCI).
- Probar S Pen, sensores, rotacion, suspension profunda.
- Probar modem (datos moviles) cuando upstream lo soporte.
- Fingerprint (Egis ET510): necesita blobs stock y TrustZone; por ahora fuera.
- Abrir y mergear el pull request; promover a `testing` y luego `ready`.
- Versionar Android rooteado (v1 kit listo en `android/v1/`, sin flashear).

## Solo lo probado en SM-T825 cuenta como funcionando

Ver `device.json` (`works` / `missing`) y el README.
