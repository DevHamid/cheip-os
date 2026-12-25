#!/bin/sh
# thermal-soak.sh - wayne (Mi 6X, sdm660/OSM cpufreq) thermal binding proof + bounded soak.
#
# Runs UNPRIVILEGED on the phone (all reads, no sysfs writes), so no sudo/askpass
# is needed. Two modes:
#
#   sh thermal-soak.sh probe            # zones, cooling devices, zone->cdev maps,
#                                       # policies/OSM rates, battery. No load.
#   sh thermal-soak.sh soak [out.csv]   # bounded load, sampled; aborts on limits.
#
# Soak defaults (override with env): DURATION=600 SAMPLE=2 SPIN=8
#   ABORT_ZONE_C=90   any thermal zone at/above this -> abort
#   ABORT_BATT_C=45   battery temperature above this -> abort
#   ABORT_CAP=15      battery capacity below this -> abort (a 3% pack lost power
#                     mid-soak on 2026-12-22; never repeat that)
#   ABORT_UV=3500000  battery voltage below this (uV) -> abort
#
# Every spinner self-terminates from $ROOT/proc/uptime, so a dropped SSH session
# cannot leave eight busy loops on the phone.
#
# Exit codes: 0 ok, 1 usage, 3 aborted on a limit, 4 preflight refused.

set -u
MODE=${1:-probe}
OUT=${2:-$HOME/thermal-soak-$(date +%Y%m%d-%H%M%S).csv}

DURATION=${DURATION:-600}
SAMPLE=${SAMPLE:-2}
SPIN=${SPIN:-8}
ABORT_ZONE_C=${ABORT_ZONE_C:-90}
ABORT_BATT_C=${ABORT_BATT_C:-45}
ABORT_CAP=${ABORT_CAP:-15}
ABORT_UV=${ABORT_UV:-3500000}

ROOT=${SYSROOT:-}          # test hook: point at a fake sysfs tree
T=/tmp/thermal-soak.$$
mkdir -p "$T" || exit 4
trap 'kill $(cat "$T"/pids 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT INT TERM

# ---- discovery: zones -------------------------------------------------------
# zone_list: "<type> <dir>"
: >"$T/zones"
for z in $ROOT/sys/class/thermal/thermal_zone*; do
  [ -r "$z/type" ] || continue
  printf '%s %s\n' "$(cat "$z/type" 2>/dev/null)" "$z" >>"$T/zones"
done

# cooling device list: "<type> <dir>"
: >"$T/cdevs"
for c in $ROOT/sys/class/thermal/cooling_device*; do
  [ -r "$c/type" ] || continue
  printf '%s %s\n' "$(cat "$c/type" 2>/dev/null)" "$c" >>"$T/cdevs"
done

# cpufreq policies: "<cpu> <dir>"
: >"$T/policies"
for p in $ROOT/sys/devices/system/cpu/cpufreq/policy*; do
  [ -r "$p/scaling_cur_freq" ] || continue
  printf '%s %s\n' "$(basename "$p")" "$p" >>"$T/policies"
done

rd1() { cat "$1" 2>/dev/null | head -n1 | tr -d ' \r\n'; }

batt_path() {  # first power_supply of type Battery
  for b in $ROOT/sys/class/power_supply/*; do
    [ "$(rd1 "$b/type")" = "Battery" ] && { echo "$b"; return 0; }
  done
  return 1
}
BATT=$(batt_path || true)

# ---- probe ----------------------------------------------------------------
probe() {
  echo "== kernel"
  uname -srm; echo "uptime: $(rd1 $ROOT/proc/uptime) s"
  echo
  echo "== thermal zones (type temp_mC policy cdevs)"
  while read -r ty z; do
    pol=$(rd1 "$z/policy")
    cds=""
    for cd in "$z"/cdev*; do
      [ -e "$cd" ] || continue
      cds="$cds $(rd1 "$cd/type")@trip$(rd1 "$cd/trip_point")/state$(rd1 "$cd/cur_state")"
    done
    [ -n "$cds" ] || cds=" NONE"
    printf '%-18s %8s  %-12s %s\n' "$ty" "$(rd1 "$z/temp")" "$pol" "$cds"
  done <"$T/zones"
  echo
  echo "== cooling devices (type max_state cur_state)"
  while read -r ty c; do
    printf '%-22s max=%-3s cur=%s\n' "$ty" "$(rd1 "$c/max_state")" "$(rd1 "$c/cur_state")"
  done <"$T/cdevs"
  echo
  echo "== cpufreq policies"
  while read -r n p; do
    echo "-- $n (cpus: $(rd1 "$p/affected_cpus"))"
    for f in scaling_driver scaling_governor scaling_min_freq scaling_max_freq scaling_cur_freq; do
      printf '   %-20s %s\n' "$f" "$(rd1 "$p/$f")"
    done
    nf=$(cat "$p/scaling_available_frequencies" 2>/dev/null | wc -w | tr -d ' ')
    echo "   rates: $nf  [$(cat "$p/scaling_available_frequencies" 2>/dev/null | tr -d '\n')]"
  done <"$T/policies"
  echo
  echo "== battery"
  if [ -n "$BATT" ]; then
    for f in capacity temp voltage_now current_now status; do
      printf '   %-12s %s\n' "$f" "$(rd1 "$BATT/$f")"
    done
  else
    echo "   (no power_supply of type Battery)"
  fi
  echo
  echo "== load"
  cat $ROOT/proc/loadavg
}

# ---- helpers --------------------------------------------------------------
max_temp_c() {  # max over zones, in C
  m=0
  while read -r ty z; do
    v=$(rd1 "$z/temp"); [ -n "$v" ] || continue
    v=$((v / 1000))
    [ "$v" -gt "$m" ] && m=$v
  done <"$T/zones"
  echo "$m"
}

zone_c() { rd1 "$2/temp" | awk '{printf "%d", $1/1000}'; }

# header from current discovery
build_header() {
  printf 't_s'
  while read -r ty z; do printf ',%s' "$ty"; done <"$T/zones"
  while read -r ty c; do printf ',cdev_%s' "$ty"; done <"$T/cdevs"
  while read -r n p; do printf ',%s_cur,%s_max' "$n" "$n"; done <"$T/policies"
  printf ',batt_c,batt_cap,batt_uv,load1\n'
}

build_line() {  # $1 = elapsed
  printf '%s' "$1"
  while read -r ty z; do printf ',%s' "$(zone_c "$ty" "$z")"; done <"$T/zones"
  while read -r ty c; do printf ',%s' "$(rd1 "$c/cur_state")"; done <"$T/cdevs"
  while read -r n p; do
    printf ',%s,%s' "$(rd1 "$p/scaling_cur_freq")" "$(rd1 "$p/scaling_max_freq")"
  done <"$T/policies"
  bt=""; bc=""; bu=""
  if [ -n "$BATT" ]; then
    bt=$(rd1 "$BATT/temp"); bc=$(rd1 "$BATT/capacity"); bu=$(rd1 "$BATT/voltage_now")
    [ -n "$bt" ] && bt=$((bt / 10))       # 0.1 C -> C
  fi
  printf ',%s,%s,%s,%s\n' "$bt" "$bc" "$bu" "$(awk '{print $1}' $ROOT/proc/loadavg)"
}

# ---- soak -----------------------------------------------------------------
soak() {
  [ -r $ROOT/sys/devices/system/cpu/online ] || { echo "no cpufreq sysfs"; exit 4; }
  batt_c=$( [ -n "$BATT" ] && rd1 "$BATT/capacity" || echo "" )
  batt_t=$( [ -n "$BATT" ] && rd1 "$BATT/temp" || echo "" )
  [ -n "$batt_t" ] && batt_t=$((batt_t / 10))
  if [ -n "$batt_c" ] && [ "$batt_c" -lt "$ABORT_CAP" ]; then
    echo "preflight: battery ${batt_c}% < ${ABORT_CAP}% - charge the phone first" >&2
    echo "preflight: a soak at this level ends in a power event, not a measurement" >&2
    exit 4
  fi
  if [ -n "$batt_t" ] && [ "$batt_t" -gt "$ABORT_BATT_C" ]; then
    echo "preflight: battery ${batt_t} C already above ${ABORT_BATT_C} C" >&2; exit 4
  fi

  echo "soak: spin=$SPIN dur=${DURATION}s sample=${SAMPLE}s out=$OUT"
  echo "soak: abort on zone>=${ABORT_ZONE_C}C batt>${ABORT_BATT_C}C cap<${ABORT_CAP}% uv<${ABORT_UV}"
  build_header >"$OUT"

  u0=$(rd1 $ROOT/proc/uptime | cut -d. -f1)
  end=$((u0 + DURATION))
  i=0
  while [ "$i" -lt "$SPIN" ]; do
    i=$((i + 1))
    # self-limiting spinner: exits at $end even if the controller dies
    sh -c "while :; do IFS=. read u _ < $ROOT/proc/uptime; [ \"\$u\" -ge $end ] && exit 0; done" &
    echo $! >>"$T/pids"
  done
  sleep 1
  echo "soak: $SPIN spinners up"

  aborted=""; rc=0
  while :; do
    now=$(rd1 $ROOT/proc/uptime | cut -d. -f1); el=$((now - u0))
    line=$(build_line "$el")
    echo "$line" >>"$OUT"
    maxc=$(max_temp_c)
    btc=""; if [ -n "$BATT" ]; then v=$(rd1 "$BATT/temp"); [ -n "$v" ] && btc=$((v / 10)); fi
    bc="";  if [ -n "$BATT" ]; then bc=$(rd1 "$BATT/capacity"); fi
    bu="";  if [ -n "$BATT" ]; then bu=$(rd1 "$BATT/voltage_now"); fi
    if [ "$maxc" -ge "$ABORT_ZONE_C" ]; then aborted="zone ${maxc}C>=${ABORT_ZONE_C}"; fi
    if [ -z "$aborted" ] && [ -n "$btc" ] && [ "$btc" -gt "$ABORT_BATT_C" ]; then aborted="battery ${btc}C>${ABORT_BATT_C}"; fi
    if [ -z "$aborted" ] && [ -n "$bc" ]  && [ "$bc" -lt "$ABORT_CAP" ]; then aborted="capacity ${bc}%<${ABORT_CAP}%"; fi
    if [ -z "$aborted" ] && [ -n "$bu" ]  && [ "$bu" -lt "$ABORT_UV" ];  then aborted="battery ${bu}uV<${ABORT_UV}uV"; fi
    [ -n "$aborted" ] && { echo "ABORT t=${el}s: $aborted"; rc=3; break; }
    [ "$now" -ge "$end" ] && break
    sleep "$SAMPLE"
  done

  kill $(cat "$T/pids" 2>/dev/null) 2>/dev/null
  wait 2>/dev/null

  echo
  echo "== summary ($OUT)"
  awk -F, '
    NR==1 { for (i=1;i<=NF;i++) h[i]=$i; n=NF; next }
    { rows++; for (i=2;i<=n;i++) if ($i+0>mx[i]) mx[i]=$i }
    /,/ {
      # first sample where a CPU cdev left state 0
      for (i=1;i<=n;i++) if (h[i] ~ /^cdev_cpufreq/ && $i+0>0 && first=="") first=$1
      # first CPU zone at/above 70 C
      for (i=1;i<=n;i++) if (h[i] ~ /^cpu[0-3]-thermal$/ && $i+0>=70 && t70=="") t70=$1
    }
    END {
      printf "samples %d\n", rows
      printf "time_to_first_cpufreq_throttle_s %s\n", (first==""?"none":first)
      printf "time_to_cpu_zone_70C_s %s\n", (t70==""?"none":t70)
      for (i=2;i<=n;i++) if (h[i] ~ /thermal|batt/) printf "peak_%s %s\n", h[i], mx[i]
    }' "$OUT"
  # stable frequency: median of the last 120 s per policy (_cur columns only)
  echo "stable_freq_last120s (median of scaling_cur_freq):"
  awk -F, 'NR==1{for(i=2;i<=NF;i++) if($i~/_cur$/) print i, $i}' "$OUT" >"$T/curcols"
  while read col name; do
    tail -n +2 "$OUT" | tail -n "$((120 / SAMPLE + 1))" \
      | awk -F, -v c="$col" '{print $c}' | sort -n > "$T/freqvals"
    nv=$(wc -l < "$T/freqvals" | tr -d ' ')
    [ "$nv" -eq 0 ] && continue
    m=$(( (nv + 1) / 2 ))
    md=$(sed -n "${m}p" < "$T/freqvals")
    mn=$(head -n1 < "$T/freqvals"); mxv=$(tail -n1 < "$T/freqvals")
    printf '  %-14s median=%s min=%s max=%s n=%d\n' "$name" "$md" "$mn" "$mxv" "$nv"
  done <"$T/curcols"
  return $rc
}

case "$MODE" in
  probe) probe ;;
  soak)  probe; echo; soak ;;
  *) echo "usage: sh $0 probe | soak [out.csv]" >&2; exit 1 ;;
esac
