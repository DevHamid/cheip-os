# E120a - Probe del PHY CSI-2 en MT6768

- Fecha: 2026-12-30
- Autor: @vicentolabs
- Datos: devices/realme-rmp2103/datos/2026-12-30-e120a-phy-probe/

## Objetivo

Primer tramo de E120 (camaras): portar el PHY MIPI CSI-2 D-PHY de MT6768
y comprobar que los tres receptores (CSI0, CSI1 y CSI2) hacen probe en
mainline sin tocar todavia seninf ni CAMSV.

## Metodo

1. MT6768 tiene el mismo bloque MIPI CSI-2 D-PHY v0.5 que MT8365/MT8183,
   con tres pares A/B en 0x11c10000, 0x11c12000 y 0x11c14000.
2. Parche 0010: anadir compatible "mediatek,mt6768-csi-rx" al driver
   phy-mtk-mipi-csi-0-5.
3. Parche 0007: anadir tres nodos PHY en mt6768.dtsi con reg de 0x2000,
   num-lanes = <4>, phy-type = <PHY_TYPE_DPHY> y #phy-cells = <0>.
4. Config: activar CONFIG_PHY_MTK_MIPI_CSI_0_5=y.
5. Compilar Image y dtbs, empaquetar el boot y flashearlo.

## Resultados (kernel E120)

- Boot work-e120/boot-rmp2103-e120.img
  (sha256 b124ecd2b44c4865d87e51865ab8a7f6bf20607e01409d40a026bf302002c0ba).
- /sys/class/phy: phy-11c10000.phy.0, phy-11c12000.phy.1 y
  phy-11c14000.phy.2, los tres enlazados al driver mtk-mipi-csi-0-5.
- Los syscon 11c10000/11000/12000/13000/14000/15000 siguen enlazados a
  clk-mt6768-mipi; no hay conflicto de recursos.
- dmesg sin errores de PHY ni de CSI. Sigue el aviso de hi846 (clock de
  24 MHz frente a 25 MHz) y los errores previos de ext4/raiz llena.
- No hay todavia /dev/v4l-subdev: faltan seninf, CAMSV y libcamera.

## Boots probados

- work-e120/boot-rmp2103-e120.img (sha256 b124ecd2...): actual.

## Que sigue

- Portar seninf como parche nuevo con nodo en mt6768.dtsi y enlazar los
  endpoints de cam0/cam1.
- Despues portar CAMSV con las ventanas de MT6768 y probar el primer
  streaming raw.
