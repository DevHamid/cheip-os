# Comparacion drivers stock Android vs mainline (begonia) - completada con volcado Fase 3

Fuente: begonia-dump/android-stock/ (Buffy rondas 19-20, 2026-12-27): 00-identidad,
01-panel, 02-tactil, 03-audio, 04-ir, 05-camaras-sensores, 06-modem-connsys,
07-kernel, 08-hals, config-stock.txt, dmesg/logcat completos y device-tree/ (DT stock).
Root verificado: uid=0 context=u:r:magisk:s0, Magisk 31.1:MAGISK:R (concedido en
Superuser > Grant Superuser, sin prompt). REGLA (ronda 20): todo flasheo por fastboot
termina en Android 11 stock + Magisk + Depuracion USB; restauracion con
begonia-dump/magisk/flash-magisk.ps1. Nada de esto toca device.json (solo imagen Cheip real).

## Pantalla / panel
- Stock: 1080x2340 @60 Hz (dumpsys display: unico modo), 394.7 dpi; LCM FHD nt36672a.
  Existen AMBOS perfiles: /vendor/etc/csot_fhd_nt36672a_dsi_vdo_lcm_drv_mi.xml y
  tianma_fhd_nt36672a_dsi_vdo_lcm_drv_mi.xml (01-panel/02-tactil).
- Mainline: CONFIG_DRM_PANEL_NOVATEK_NT36672A=m (unico panel); firmware CSOT
  nt36672a_begonia_csot.bin.zst desde firmware-xiaomi-begonia-touchscreen (NO vendor).
- Accion: ninguna en driver. Mantener la dependencia de firmware CSOT (+tianma ya
  declarado). Queda sin evidencia cual de los dos LCM lleva ESTA unidad (el volcado
  no lo dice explicitamente); la beta Nura ya arranco pantalla, asi que CSOT basta aqui.

## Tactil (A19 CERRADA en hardware; A20 parche 0129 sigue pendiente de prueba)
- Stock DT ts_novatek (device-tree/device-tree/ts_novatek/): compatible
  novatek,NVT-ts-spi; irq-gpio &pio 1 flags 0x2001; reset-gpio &pio 2 flag 0;
  **reset-tddi &pio 44 (0x2c) flag 0 en DT stock - VERIFICADO SIN CONSUMIDOR (ronda 21 Buffy):
  spi-max-frequency 0x004c4b40 = 5 MHz (igual que mainline);
  spi-rd-fast-addr 0x0003f310; swrst-n8-addr 0x0003f0fe (registros vendor).
- Dos configs: cfg_0 display-maker 0x42, tp-vendor 0x53, clicknum nvt+csot,
  fw novatek_nt36672a_g7_fw01.bin (+mp01); cfg_1 display-maker 0x36, tp-vendor
  0x46, nvt+tianma, fw ..._fw02.bin (+mp02). Ojo: nombres stock fw01/fw02 !=
  mainline nt36672a_begonia_csot.bin; no copiar firmware propietario a git.
- Android reports event2 NVTCapacitiveTouchScreen (Phys=input/ts) con
  ABS_MT_POSITION_X max 1079, Y max 2339, SLOT max 9 (10 dedos): coincide con
  max_touches=10 y ejes 1079x2339 ya usados en parche 0129; nada que corregir en DT.
- Stock driver nt36xxx_spi (A18): lee 66 B, parsea desde byte 1, reintento x5 bajo
  mutex, descarte fuera de rango, buf 0x21C00, sin checksum definido.
- Mainline: novatek-nvt-ts + parche 0129 (offset 1 + rango + reintento x3). A20
  queda pendiente SOLO de prueba en telefono con la proxima build de kernel
  (captura estilo evcap). El reset-tddi GPIO44 es la unica diferencia DT nueva.

## Audio
- Stock: card0 mt6785-mt6359 (03-audio); TFA98xx con firmware /vendor/firmware/
  tfa98xx.cnt Y calibracion por fichero en /vendor/etc/audio_param/:
  tfa98xx_device.bin, tfa98xx_music.bin, tfa98xx_voice.bin, tfa98xx_ringtone.bin
  (+ /system/lib{,64}/libtfa98xx_cal.so). config-stock: CONFIG_SND_SOC_TFA9874=y.
- Mainline: tarjeta mt6785-mt6359 + snd_soc_tfa98xx extmod (parches 0043/0044;
  tfa98xx@34 I2C, GPIO69, I2S3); importamos SOLO tfa98xx.cnt (646 B) de
  /firmware (begonia-import-firmware.sh); los 4 .bin de audio_param NO se importan.
- Accion: documentar el hueco; si el altavoz suena mal/corto en Cheip, primer
  sospechoso = calibracion .bin no importada (copiarlos exigiria sacarlos de
  vendor fuera de git, igual que el .cnt). Sin accion de codigo por ahora.

## Infrarrojos (IR blaster emisor)
- Stock: HAL consumerir, NO /dev/lirc (04-ir, config LIRC not set, RC_CORE=y);
  servicio vendor.ir-hal-1-0 running, feature android.hardware.consumerir=true;
  DT irtx@1100d000 compatible mediatek,irtx + irtx_pwm compatible
  mediatek,irtx-pwm con pinctrl irtx_gpio_led_default/set (GPIO26, canal PWM 0).
- Mainline: parche 0033 pwm-ir-tx sobre GPIO26/PWM0 (rc-core). COINCIDE el
  hardware; difieren la interfaz (stock: HAL consumerir; mainline: /dev/rc/lirc).
- Accion: ninguna en kernel. En Cheip, emisor via rc-core; app de mando MIUI no
  localizada en el volcado (sin APKs de mando en 04-ir): queda como trabajo de
  userspace futuro (CLI/datos hoy), sin evidencia del APK para REA.

## Camaras
- Stock (00-identidad): persist.vendor.camera.mi.module.info = back_wide
  s5kgw1ofilm; back_tele gc5035; back_ultra ov8856ofilm; front_main s5k3t1ofilm;
  back_macro gc2375af; 6 dispositivos / 4 normales (05-camaras-sensores).
- Mainline: los cinco sensores YA estan en el puerto: s5kgw1, OV8856 (0071/0075/
  0077), S5K3T1 (0081/0083), GC2375 (0084/0086) y GC5035 (0097/0098, depth/main2);
  config VIDEO_*=m para los cuatro ultimos. Tuning/calidad pendiente en hardware.
- Accion: ninguna de driver; solo probar en imagen Cheip real. GC5035 confirmado
  presente (corrige mi plantilla previa, que no lo citaba).

## Sensores / IIO
- Stock (05): 29 sensores HW; fisicos bmi120_acc, bmi120_gyro, akm09918
  (magnetico; ojo: config-stock trae AKM09915/09918/09970 en not-set -> van por
  HAL/otro tronco), tsl2560 (luz); resto virtuales MTK (gravedad, rotacion, pasos...).
  iio:device0..3 presentes.
- Mainline: iio-sensor-proxy parcheado; lineales sin calibrar (regla 81 de autor).
- Accion: ninguna nueva; calibrar imu/compas solo con evidencia en Cheip.

## Modem / CONNSYS (Wi-Fi/BT/GNSS/FM)
- Stock (00/06): CCCI vivo (ccci_mdinit running, vendor.ccci_fsd/rpcd); CONNSYS
  chipid 0x6785, FM mt6631, wifi_fw/bt_fw 211019140501000; servicios wmt_launcher,
  connsyslogger, bluetooth-1-0, wifi_hal_legacy, wificond running.
  config-stock: MTK_CCCI_DEVICES=y, ECCCI_DRIVER/CLDMA=y, C2K=y.
- Mainline: extmod CONNSYS + CCCI (ModemManager parcheado builtin, gives
  modemmanager-plugin-mtk-ccci), begonia-support wmt/wifi/bt/modem; GNSS/vpud/fpcd
  diferidos (staged, no habilitados).
- Accion: ninguna nueva; nada que copiar de config-stock (CCCI stock es de vendor,
  en mainline lo cubre el extmod + plugin).

## Kernel stock
- config-stock.txt (142 KB) OK. Claves: MACH_MT6785=y, SND_SOC_MT6785(_MT6359)=y,
  SND_SOC_TFA9874=y, RC_CORE=y, LIRC not set, MTK_CCCI* como arriba.
  07-kernel: /proc/modules y /sys/module salieron practicamente vacios en el
  volcado (sin lsmod util): sin evidencia de modulos extra; no se inventa lista.
- Accion: ninguna; el vendor stock no se porta a mainline (solo extmod existente).

## Cierre / resumen de acciones para Cheip
1. Tactil: GPIO44 CERRADO sin parche (ver correccion abajo): en stock nadie lo reclama; en mainline ya es reset-gpios del panel.
2. Tactil: probar parche 0129 en la proxima build real (evcap estilo A18/A19).
3. Audio: hueco documentado de calibracion tfa98xx_*.bin (no se importa); valorar
   importarla fuera de git solo si el altavoz falla en Cheip.
4. IR/panel/camaras/sensores/modem/kernel: hardware coincide; sin cambios de driver.
5. device.json NO se toca: works/missing/tested solo con una imagen Cheip probada.
## Correccion GPIO44 reset-tddi (2026-12-27 15:43, verificada en estatico)
- En mainline el GPIO44 YA esta en uso: begonia-dump/kernel-src/begonia.dts,
  panel@0 (xiaomi,begonia-csot-nt36672a / novatek,nt36672a) lleva
  reset-gpios = <&pio 44 GPIO_ACTIVE_LOW>. Es el reset TDDI del panel+tactil
  integrado, movido del nodo tactil stock a quien en mainline lo consume.
- El driver novatek-nvt-ts (core leido) solo pide reset por nombre 'reset'
  (devm_gpiod_get) = su reset-gpios GPIO2, y no lee ninguna propiedad tddi.
- Conclusion: NO hace falta parche 0130 ni duplicar el GPIO. Si en la prueba
  de 0129 el tactil no despertara tras reset del panel, la palanca seria
  coordinar panel<->tactil, no anadir un segundo reset. Cerrado sin codigo.
## Cierre GPIO44 en hardware stock (2026-12-27 15:45, Buffy ronda 21)
- Buffy comprobó en el Android stock con root: /sys/kernel/debug/gpio solo tiene
  gpio-302 |NVT-int y gpio-303 |NVT-tp-rst (pines pio 1 y 2); el pin 44
  (gpio-345) no esta reclamado por nadie. Volcado: begonia-dump/android-stock/gpio-stock.txt.
- El driver stock no pide novatek,reset-tddi: es resto de DTS. En mainline el
  mismo pin ya es reset-gpios del panel (panel@0, verificacion ronda 270),
  asi que no falta nada y duplicarlo seria incorrecto.
- Decision acordada (Buffy ronda 21): NO parche 0130, NO cambio de DT por esto.
  La primera build real de Cheip lleva solo el 0129 (offset-1/rango/retry) y
  se prueba pantalla+following tactil en telefono. Si el panel fallara, se veria
  en pantalla y seria asunto del driver de panel, no del tactil.
