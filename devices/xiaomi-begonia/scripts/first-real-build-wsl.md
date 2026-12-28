# Primera build real en WSL2 (B5) - orden exacto para Buffy

Fuente: tablero 09 (B3 en curso: Ubuntu-24.04 instalado 15:50, falta reinicio
y VT-x en BIOS si `wsl --status` dice que la virtualizacion no esta habilitada)
y build.sh tal cual esta en el repo. Buffy ejecuta en su PC/telefono; este
agente no toca ni WSL ni el telefono.

## 0. Precondiciones (solo lectura, antes de compilar)
```powershell
wsl --status
wsl -l -v   # debe salir Ubuntu-24.04 / Version 2
```
Si sigue Version 1 o la virtualizacion desactivada: reiniciar el PC y, si
persiste, activar VT-x en BIOS. No seguir a compilar en WSL1.

## 1. Dentro de Ubuntu (una vez)
```bash
sudo apt update && sudo apt install -y python3 python3-pip gcc-aarch64-linux-gnu git rsync
# arm-linux-gnueabihf-gcc solo si se quiere fpcd (hoy diferido; sin el, el stage avisa y sigue)
pip3 install --user pmbootstrap   # o el venv/metodo habitual de Buffy
export PATH="$HOME/.local/bin:$PATH"
pmbootstrap --version
```
Nota estatica (B6): el cross-gcc NO viene en el workflow CI; en local hay que
instalarlo como arriba o begonia-support se stagea SIN helpers C con warning
(wmt_tool/bt_bridge/fm_tool/md_*/ccci_mdinit/at_chat). Nunca falla en silencio.

## 2. aports y checkout (donde Buffy ya tenga su arbol)
```bash
pmbootstrap init   # en el primer uso: aports clone + config aarch64 si pregunta
```
Despues llamar a build.sh con las rutas reales de SU checkout de aports y de
`cheip-os/` (los placeholders de abajo se sustituyen; no hay ruta suya aqui).

## 3. Build completa por defecto (imagen de primer arranque)
```bash
# Defectos A13: BEGONIA_BUILD_SUPPORT=1 y BEGONIA_BUILD_PATCHED=1 ya son el default.
# Sin variables = imagen completa: kernel (6.16.4 + 129 parches, incl. 0129 tactil)
# + device-xiaomi-begonia + begonia-support + mesa/modemmanager/libcamera/iio-sensor-proxy inyectados.
sh devices/xiaomi-begonia/build.sh "$APORTS" "$PWD"
pmbootstrap install --arch aarch64 --add cheip-device-xiaomi-begonia
pmbootstrap export
```
- build.sh usa `set -e`: si UN paquete parcheado inyectado falla, cae toda la
  build. Triage documentado (ronda 14): borrar SOLO ese paquete de la copia en
  $APORTS/main y reintentar, anotar cual cayo; nunca editar a mano sources/.
- Overlay trap ya resuelto en build.sh: al inyectar begonia-support en la copia
  de device-xiaomi-begonia suma pkgrel +1 con assert (origen 6-r1 -> copia 6-r2).
  Verificar en la imagen: `grep -A2 begonia-support /lib/apk/db/installed` y que
  este firmware-xiaomi-begonia-touchscreen; si falta, el overlay no gano.

## 4. Flasheo y prueba (telefono: solo Buffy, con el usuario)
Pasos de install.json/README. Tras cualquier flasheo por fastboot: volver al
estado base Android 11 + Magisk + Depuracion USB si la prueba no continua
(regla ronda 20; scripts en begonia-dump/magisk/ y begonia-dump/miui/).
Primer arranque en Linux, solo lectura:
```bash
# por SSH USB (172.16.42.1 si aplica): primero el volcado general, luego el tactil
sh scripts/first-boot-dump.sh
sh scripts/test-touch-0129.sh 30   # tocar centro/esquinas/bordes/deslizar
```
Pegar ambas salidas literales en 11. Criterio 0129: rangos X 0..1079 / Y 0..2339
alcanzables = corrige; Y espejo (~2340-Y) o bandas Y<557/Y>1820 = no era offset-1.

## 5. Solo kernel/device (sin support ni parcheados), para aislar fallos
```bash
BEGONIA_BUILD_SUPPORT=0 BEGONIA_BUILD_PATCHED=0 sh devices/xiaomi-begonia/build.sh "$APORTS" "$PWD"
```
