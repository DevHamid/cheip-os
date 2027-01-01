#!/bin/sh
# test-touch-0129.sh - captura de SOLO LECTURA para probar el parche 0129
# (offset-1 byte, descarte fuera de rango, reintento SPI x3) en el primer
# arranque real de Cheip/Nura con kernel nuevo. No escribe nada en el sistema.
# Uso (por SSH en el telefono ya arrancado en Linux):  sh test-touch-0129.sh [segundos]
# Durante la captura toca a proposito: centro, las 4 esquinas, los 4 bordes
# y desliza en vertical y en horizontal. La salida se pega tal cual en 11.
set -u
SECS=${1:-30}
case $SECS in ''|*[!0-9]*) SECS=30;; esac
echo "=== FECHA / KERNEL ==="
date; uname -a
echo "=== DISPOSITIVO TACTIL (nombre y ejes ABS) ==="
DEV=""
for ev in /sys/class/input/event*; do
  [ -e "$ev/device/name" ] || continue
  name=$(cat "$ev/device/name" 2>/dev/null)
  case "$name" in
    *nvt*|*NVT*|*Novatek*|*novatek*|*touch*|*Touch*|*Capacitive*)
      echo "CANDIDATO $ev name=$name"
      for a in ABS_MT_POSITION_X ABS_MT_POSITION_Y ABS_MT_TOUCH_MAJOR ABS_MT_PRESSURE; do
        f="$ev/device/capabilities/abs/$a"
        [ -e "$f" ] && echo "  $a = $(cat "$f")"
      done
      [ -z "$DEV" ] && DEV="/dev/input/${ev##*/}"
      ;;
  esac
done
echo "=== /proc/bus/input/devices (bloques utiles) ==="
grep -i -B2 -A6 -E 'nvt|novatek|Capacitive' /proc/bus/input/devices 2>/dev/null | head -60
echo "=== DMESG tactil/panel (ultimas 80 lineas utiles) ==="
(dmesg 2>/dev/null || journalctl -k --no-pager 2>/dev/null) | grep -i -E 'novatek|nvt|nt36672|touch|ts_|spi5' | tail -80
if [ -z "$DEV" ]; then
  echo "RESULTADO: no se encontro dispositivo tactil por nombre; pega la seccion de arriba entera."
  echo "=== FIN ==="
  exit 0
fi
if ! command -v timeout >/dev/null 2>&1; then echo "AVISO: sin comando timeout; captura sin limite (Ctrl-C)."; fi
run_capture() {
  if command -v timeout >/dev/null 2>&1; then timeout "$SECS" "$@" 2>&1; else "$@" 2>&1; fi
}
if command -v getevent >/dev/null 2>&1; then
  echo "=== CAPTURA getevent ${SECS}s en $DEV (toca centro/esquinas/bordes/desliza) ==="
  run_capture getevent -lt "$DEV" || echo "(getevent termino: codigo $?)"
elif command -v evtest >/dev/null 2>&1; then
  echo "=== CAPTURA evtest ${SECS}s en $DEV (toca centro/esquinas/bordes/desliza) ==="
  run_capture evtest "$DEV" || echo "(evtest termino: codigo $?)"
else
  echo "RESULTADO: ni getevent ni evtest en esta imagen; pega dmesg y /proc/bus/input/devices de arriba."
fi
echo "=== FIN ==="
echo "Interpretacion rapida (la cierra el otro agente):"
echo " - Y invertida (tocas arriba y sale abajo) o bandas muertas Y<557/Y>1820 => offset-1 NO era la causa."
echo " - Rangos sanos 0..1079 / 0..2339 y esquinas alcanzables => 0129 corrige el desplazamiento."
echo " - Fantasmas cortos al soltar => revisar slot/tipo 3 (release) en el log."
