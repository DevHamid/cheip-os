# E120c - CAMSV de MT6768 en mainline (preparado, sin flashear)

- Fecha: 2026-12-30
- Autor: @vicentolabs
- Datos: (sin prueba en la tablet; no hay carpeta datos/)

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

## Resultados

- Kernel E120c compilado:
  - boot `work-e120c/boot-rmp2103-e120c.img`
    (sha256 93403a70..., 17.971.200 B)
  - Image sha256 a749e2713d2f2498106c4cb4bc790b3ef6fc6de50d2d4f8bed85d89b7f0eec00
  - dtb sha256 9977a6648554b238c20f9a03eeabf0a588570da5627f3e87f89b8aeee8b17a34
  - El dtb contiene camsv@1a050000, camsv@1a051000 y el compatible
    mediatek,mt6768-camsv.
- El boot NO se ha flasheado: la tablet no estaba conectada por USB.
- Parches en el repo: 0007 actualizado (sha512 cf3840e1...) y 0012
  nuevo (sha512 a2275f77...); APKBUILD con los sha512 nuevos y config
  actualizada.

## Que sigue

- Pedir fastboot, flashear solo boot E120c y comprobar dmesg
  (mtk-camsv probe, /dev/media0 con camsv0/camsv1, /dev/video*) y que
  seninf sigue enlazado.
- Anadir libcamera/libcamerasrc y probar la primera captura raw.
