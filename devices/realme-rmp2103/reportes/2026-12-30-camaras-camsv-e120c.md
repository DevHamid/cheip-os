# E120c - CAMSV de MT6768 en mainline

- Fecha: 2026-12-30
- Autor: @vicentolabs
- Datos: devices/realme-rmp2103/datos/2026-12-30-e120c-camsv-probe/

## Objetivo

Tercer tramo de E120 (camaras): portar el motor de captura CAMSV de
MT6768 para cerrar la cadena seninf -> CAMSV -> memoria, antes de
anadir libcamera.

## Metodo

1. Base: drivers de CAMSV de ISP3.0 (mtk_camsv.h, mtk_camsv_hw.c,
   mtk_camsv_hw.h, mtk_camsv_reg.h, mtk_camsv_video.c) en
   drivers/media/platform/mediatek/isp/.
2. Parche 0012: anade esos ficheros, CONFIG_MTK_CAMSV en isp/Kconfig,
   mtk-camsv en isp/Makefile, compatible "mediatek,mt6768-camsv" y las
   ventanas de registro de MT6768.
3. Parche 0007: anade camsv0 (0x1a050000, IRQ 258) y camsv1
   (0x1a051000, IRQ 259) en mt6768.dtsi (clocks cam/camtg/camsv, iommu
   CAM_IMGO/SOC0..2, power-domain CAM) y enlaza en el DTS de la placa
   seninf port 4/5 (MUX0/MUX1) -> camsv0/camsv1.
4. Config: CONFIG_MTK_CAMSV=y; VIDEOBUF2_CORE/V4L2/MEMOPS/DMA_CONTIG
   pasan a y (los selecciona CAMSV).
5. Compilar Image y dtbs, empaquetar boot.
6. Flashear solo boot (sin tocar la cache E115) y comprobar por SSH
   dmesg, /dev y sysfs.

## Resultados (kernel E120c en la tablet)

- Boot flasheado: `work-e120c/boot-rmp2103-e120c.img`
  (sha256 93403a704bec5084d4941fbe547d6dd70f8f27bbbdb522fa6b9f690521c2736e,
  17.971.200 B). Tablet arranca y responde por SSH en 192.168.7.2.
- Kernel: `7.4.0-rc6-next-20261211-g3691632d783d-dirty #39`.
- Dos CAMSV enlazados al driver `mtk-camsv-isp`:
  - `/soc/camsv@1a050000` -> `1a050510.camsv`, IRQ 260
  - `/soc/camsv@1a051000` -> `1a051510.camsv`, IRQ 261
  - dmesg: `mtk-camsv-isp 1a050510.camsv: camsv irq 260 fbc off
    (scratch buffer) out_mode 0` y la misma linea para 1a051510.
- Nodos nuevos:
  - `/dev/video0` = `1a050510.camsv video stream`
  - `/dev/video1` = `1a051510.camsv video stream`
  - `/dev/media0`
  - `/dev/v4l-subdev0` = `1a040000.seninf`
  - `/dev/v4l-subdev1` = `hi846 2-0020`
  - `/dev/v4l-subdev2` = `gc08a3 4-0031`
  - `/dev/v4l-subdev3` = `1a050510.camsv`
  - `/dev/v4l-subdev4` = `1a051510.camsv`
- `1a040000.seninf` sigue enlazado a `mtk-seninf`; hi846 sigue leyendo
  chip id 08 46 y gc08a3 sigue enlazado. dmesg solo muestra los ciclos
  de dependencia resueltos y el aviso conocido de clock 24/25 MHz de
  hi846; sin errores de probe de camara.
- Sin captura todavia: la tablet no tiene media-ctl, v4l2-ctl ni yavta,
  y falta libcamera/libcamerasrc.

## Boots probados

- work-e120c/boot-rmp2103-e120c.img (sha256 93403a70...): actual.
- work-e120b/boot-rmp2103-e120b.img: anterior, seninf.

## Que sigue

- Anadir libcamera/libcamerasrc y probar la primera captura raw con
  /dev/video0 y /dev/video1.
- Revisar la ruta seninf -> CAMSV en streaming (MUX/CAM mux) cuando
  libcamera pida formato.
