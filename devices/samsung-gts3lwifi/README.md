# Samsung Galaxy Tab S3 (`samsung-gts3lwifi` - SM-T820 / SM-T825)

Español | [English](README.en.md) | [Русский](README.ru.md) | [中文](README.zh.md)

Consegui que Cheip OS 0.6.46 corra en mi SM-T825. Arranca por lk2nd y llega al
shell a 2048x1536. Esta pagina dice lo que funciono cuando lo probe y lo que
todavia no. `device.json` tiene la misma lista en forma legible por maquina
(`works` / `missing`, `tested: 0.6.46`).

El port cubre las dos tablets:

- **SM-T820** (Wi-Fi, `gts3lwifi`, APQ8096, `qcom,msm-id = 291`)
- **SM-T825** (LTE, `gts3llte`, MSM8996, `qcom,msm-id = 246`)

Comparten un kernel y un rootfs. lk2nd elige el arbol de dispositivo segun
`qcom,msm-id` y `board-id`, asi que no necesite dos imagenes.

## Lo que probe (SM-T825, 27 dic 2026)

- La pantalla funciona. 2048x1536 Super AMOLED (`ams968hh01`) a 60 Hz.
- La GPU funciona. Adreno 530 con `freedreno`; el shell corre en
  `linuxkms-femtovg` y `skia-opengl`.
- El tactil funciona. El Synaptics s5807 (RMI4) responde a toques reales y el
  digitalizador W9019 tambien se registra. El S Pen todavia no hace nada.
- Wi-Fi y Bluetooth funcionan. QCA6174 escanea, se une a mi red de 5 GHz y el
  controlador Bluetooth aparece bajo BlueZ. Los archivos de firmware salen de la
  propia tablet (ver Notas).
- La reproduccion de audio funciona por ADSP.
- Bateria y carga reportan bien por el medidor SM5705.
- La linterna funciona.
- Waydroid funciona. F-Droid y Aurora arrancan, aunque el primer inicio es lento
  mientras el contenedor despierta.

Lo que todavia no funciona: S Pen, camara, microfono, sensores, rotacion,
suspension, huella, modem. Las camaras son el fallo mas cercano: IMX258 y S5K5E3
aparecen por libcamera y luego abrir una se agota en el bus CCI. Inclui archivos
de ajuste softisp chicos en `pkg/` porque el pipeline los necesita cuando se
arregle ese timeout. El microfono lista rutas ALSA pero no graba; necesita una
ruta UCM propia para esta tablet. El lector de huellas Egis ET510 necesita blobs
stock y TrustZone, asi que lo deje fuera.

Dos ajustes salieron de probar en la tablet misma. La escala automatica de UI
(5,69) hacia todo enorme y 1,5 era muy chico, asi que `pkg/shell.env` fija
`SLINT_SCALE_FACTOR=2.5`. `gts3-cpu-governor` tambien fija todos los nucleos al
governor `performance` con piso de 1,2 GHz, porque `cheip-helper` lo resetea a
`schedutil` y la UI se sentia lenta despues de cada reinicio.

Las fotos de mi tablet estan en esta carpeta: `01-home-cheip-os-galaxy-tab-s3.jpg`
(pantalla de inicio, Aurora Store visible), `02-about-cheip-os-0.6.46.jpg`
(pagina Acerca de la tablet) y `03-lockscreen-cheip-os.jpg`.

## Install

lk2nd va en la particion `boot` y Cheip OS va en `userdata`, lo que reemplaza
Android. Los pasos completos estan en [`install.json`](install.json); aca va la
version corta.

Riesgos: flashear borra los datos de la tablet. Antes de empezar, respalda tus
fotos, documentos y la particion `efs` (tiene el IMEI). Para volver a Android,
flashea el firmware stock exacto de tu modelo y CSC con Odin.

1. Respaldar la tablet y flashear lk2nd en la particion boot con Odin.
2. Desde el fastboot de lk2nd: `fastboot flash boot boot.img` y
   `fastboot flash userdata samsung-gts3lwifi.img`.
3. `fastboot reboot`.

Para volver a Android: entrar a modo Download y flashear el firmware stock de tu
modelo exacto y CSC con Odin 3.14.4.

## Archivos de esta carpeta

- [`device.json`](device.json) - estado y la lista works/missing.
- [`install.json`](install.json) - los pasos que muestra el instalador web.
- [`pkg/`](pkg) - el paquete `cheip-device-samsung-gts3lwifi`. Estos helpers
  OpenRC reemplazan las unidades systemd de `device-samsung-gts3lwifi`;
  [`pkg/gts3-openrc-compat.md`](pkg/gts3-openrc-compat.md) mapea cada uno.
- [`kernel/README.md`](kernel/README.md) - de donde sale el kernel y como esta
  fijado.
- [`build.sh`](build.sh) - compila los paquetes de dispositivo y kernel desde
  [wh1ter0z3/gts3lwifi-mainline](https://github.com/wh1ter0z3/gts3lwifi-mainline),
  fijado al commit `2f7425911323c3261133bed6aeacfe368ff5f83a` y verificado por
  sha512 del tarball. Con el argumento `image` tambien instala y exporta una
  imagen flasheable.
- [`PROGRESS.md`](PROGRESS.md) - registro de lo intentado, lo que paso y lo que
  queda.

## Notas de portado

En el primer arranque `venus` puede fallar con -2 hasta que `gts3-firmware` copie
sus archivos, y lo mismo puede pasar una vez con los archivos SLPI/ADSP. Wi-Fi
tambien depende de que `board-2.bin` llegue de la misma forma. Si falta Wi-Fi o
audio justo despues del primer arranque, reinicia una vez y revisa de nuevo antes
de asumir que algo esta roto.

## Notas

No hay firmware propietario ni imagenes stock en esta carpeta. No borres ni
formatees `efs`, `modem`, `apnhlos` ni `system`: `gts3-firmware` lee el firmware
de Wi-Fi, GPU, Venus, ADSP y SLPI mas los datos de calibracion de sensores de
esas particiones en el primer arranque.
