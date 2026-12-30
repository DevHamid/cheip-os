# E120b - Seninf de MT6768 en mainline

- Fecha: 2026-12-30
- Autor: @vicentolabs
- Datos: devices/realme-rmp2103/datos/2026-12-30-e120b-seninf-probe/

## Objetivo

Segundo tramo de E120 (camaras): portar el receptor MIPI CSI-2 (seninf)
de MT6768 para que enlace con los sensores hi846 y gc08a3 ya probados en
E119 y con los PHY CSI-2 de E120a, sin tocar todavia CAMSV ni libcamera.

## Metodo

1. Base: driver mtk-seninf de MT8183 (/tmp/opencode/mt8183-camera) con
   mtk_seninf.c, mtk_seninf_reg.h, Kconfig y Makefile en
   drivers/media/platform/mediatek/isp/.
2. Parche 0011: compatible "mediatek,mt6768-seninf", configuracion
   seninf_6768_conf (nb_inputs = 4, nb_muxes = 4, nb_outputs = 4,
   init_top_ctrl y mapa de puertos propio CSI0 -> SENINF1, CSI1 ->
   SENINF3, CSI2 -> SENINF4, CSI0B -> SENINF2), CSI2 en
   mtk_seninf_csi2_setup_phy (registro 0x24) y dos ajustes de API de
   7.4: v4l2_get_link_freq() recibe el media_pad remoto y set_fmt()
   recibe client_info.
3. Parche 0007: nodo seninf@1a040000 en mt6768.dtsi (reg 0xa000, clocks
   CLK_CAM_SENINF y CLK_TOP_SENINF_SEL, power-domain CAM, phys CSI0/1/2
   y ports 0..3) y enlaces en rmp2103.dts: cam0 hi846 -> CSI0/port 0 y
   cam1 gc08a3 -> CSI1/port 1; en el lado seninf clock-lanes = 2 y
   data-lanes = <1 3 0 4> (0xc9), los sensores conservan sus lanes.
   Tambien anade el DTB de la placa al Makefile de mediatek.
4. Config: CONFIG_MTK_SENINF30=y.
5. Compilar Image y dtbs, empaquetar boot, flashear solo boot y
   comprobar dmesg, /dev/media*, /dev/v4l-subdev* y sysfs.

## Resultados (kernel E120b)

- Boot work-e120b/boot-rmp2103-e120b.img
  (sha256 7b7a88c59d018aa544d3bc983a96edd587d525b2ecef4b480c1a9ef36deecf28).
  Image 01ef4dae...; dtb 72ef91d0....
- Tras flashear boot y reiniciar, SSH root en 192.168.7.2 responde.
- 1a040000.seninf enlazado al driver mtk-seninf.
- /dev/media0 y /dev/v4l-subdev0..2 presentes:
  v4l-subdev0 = 1a040000.seninf, v4l-subdev1 = hi846 2-0020,
  v4l-subdev2 = gc08a3 4-0031.
- dmesg: "mc: Linux media interface: v0.10", ciclos de dependencia
  seninf<->sensores resueltos (Fixed dependency cycle(s)) y sin errores
  de probe. Sigue el aviso conocido de hi846 (clock 24 MHz frente a
  25 MHz).
- No hay /dev/video* ni debugfs de seninf; la tablet no tiene media-ctl,
  v4l2-ctl ni yavta. La captura no funciona todavia.

## Boots probados

- work-e120b/boot-rmp2103-e120b.img (sha256 7b7a88c5...): actual.
- work-e120/boot-rmp2103-e120.img: anterior, PHY CSI-2.

## Que sigue

- Portar CAMSV (ventanas de MT6768, IRQ, clocks, larb3/IOMMU), unir sus
  salidas a los outputs 4..7 de seninf y probar el primer streaming raw.
- Anadir libcamera/libcamerasrc.
- Empezar el audio: identificar el amplificador real en i2c6, revisar
  ruta I2S/AFE, codec mt6358 y drivers mainline aw88xx.
