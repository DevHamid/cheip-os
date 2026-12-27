# wayne thermal verification plan — prove the 70/80/90 °C CPU cooling maps bind the OSM cpufreq cooling devices

Card `t_137dd948`. Offline source analysis only (no device attached). The commands below are
run on the phone when the cheip unit (serial 884402d) is on the PC hop; this document is the
exact procedure + pass/fail criteria.

## 1. What is being verified (the map under test)

The thermal map merged in PR #73 (docs-repo commit `3a7f3af2` / `ed4580b4`; kernel-src branch
`thermal/wayne-real-cooling-maps`, commit `1c243445d`), which **replaced** the old single-map
`0006` patch. It is the stepped map in `arch/arm64/boot/dts/qcom/sdm630.dtsi` (the wayne DT is
`sdm660-xiaomi-wayne.dts` → `sdm660-xiaomi-jasmine.dts` → `sdm660.dtsi` → `sdm630.dtsi`).

Each of the five CPU-side zones (`cpu0-thermal`, `cpu1-thermal`, `cpu2-thermal`,
`cpu3-thermal`, `pwr-cluster-thermal`) carries **three passive cooling maps** bound to **both**
cpufreq policies, plus the 110 °C critical trip:

| trip (passive) | little cluster cdev (via `&cpu4`) | big cluster cdev (via `&cpu0`) |
|---|---|---|
| 70 °C  (trip0) | state window [1, 5]  | state window [1, 7]  |
| 80 °C  (trip1) | state window [6, 13] | state window [8, 18] |
| 90 °C  (trip2) | state window [14, 20]| state window [19, 27]|

`gpu-thermal` (sanity, not the target): 85 °C passive → `adreno_gpu` [1,2]; 90 °C hot → [3,5];
110 °C critical. `aoss-thermal` / `cpuss0-thermal` / `cpuss1-thermal` keep hot-only trips and no
maps (expected: no cpufreq cdev bound).

**DT-derived cluster topology (authoritative, resolves the cpu4/cpu0 representatives):**
- `cpu-map cluster0` = `cpu4, cpu5, cpu6, cpu7` (reg 0x0–0x3, L2_0, capacity 1024, pwrcl OSM) → **little** cluster → 21 OPPs → cooling device `max_state 20`.
- `cpu-map cluster1` = `cpu0, cpu1, cpu2, cpu3` (reg 0x100–0x103, L2_1, capacity 1126, perfcl OSM) → **big** cluster → 28 OPPs → cooling device `max_state 27`.
- So `&cpu4` reaches the little (max_state 20) cdev and `&cpu0` reaches the big (max_state 27) cdev. Every window is inside its cdev's max_state (little: 5/13/20 ≤ 20; big: 7/18/27 ≤ 27) — **no window is out of range**, so no binding should be clamped or dropped.
- On the device the two cpufreq cooling devices are observed as `cpufreq-cpu0` (max_state 20, little/policy0) and `cpufreq-cpu1` (max_state 27, big/policy1). The plan below is deliberately **name-agnostic**: it works on "the two cpufreq-* cdevs" so a different policy->cpu naming cannot produce a false fail. The observed names are the expected reference.

**Driver note.** The cooling devices are the OSM cpufreq policies' cpufreq cooling devices.
On this tree the policies come from `cpufreq-dt` over the OSM clock
(`qcom,sdm660-cpu-clock-osm`, patch 0004; the driver's own header notes it plays the role
`qcom-cpufreq-hw.c` plays on SDM845+). The verification is through `/sys/class/thermal/*` and
`/sys/devices/system/cpu/cpufreq/*` and is driver-agnostic: proving the thermal maps drive the
two `cpufreq-*` cdevs and that `scaling_max_freq` follows those cdevs proves the bind to the
OSM DVFS.

**Preconditions:**
- Phone (884402d) on the PC hop, booted with the PR #73 DTB. Access: `ssh -F <card>/sshc_wayne phone` (ProxyJump via `pc`), or `wayne-connect.sh ssh` when available.
- Tier 1 (static) needs **no root** and no load. Tier 2 (functional) needs **root** (`su`/`adb root`). Tier 3 (soak) needs **no root** but a **charged** pack (≥ 15 % cap, battery ≤ 40 °C, ≥ 3.55 V — the 2026-12-22 attempt at 3 % / 0.35 A ended in a hard power event; never repeat that).

## 2. Tier 1 — static linkage proof (unprivileged, the core deliverable)

Proves the DTS cooling-maps were parsed and registered: each CPU-side zone exposes the two
cpufreq cdevs at each passive trip, with the right trips, and no zone is missing a binding.
Prints the full zone→cdev linkage and a verdict.

Run on the phone:
```sh
sh -s <<'EOF'
D=/sys/class/thermal; fail=0
note(){ echo "FAIL: $*"; fail=1; }
# --- 1. cpufreq cooling devices present, exactly two ---
cpf=""
for c in $D/cooling_device*; do
  ty=$(cat "$c/type" 2>/dev/null) || continue
  case "$ty" in cpufreq-*) cpf="$cpf $c";; esac
done
echo "== cpufreq cooling devices =="
for c in $cpf; do echo "  $(basename $c) type=$(cat $c/type) max_state=$(cat $c/max_state) cur=$(cat $c/cur_state)"; done
n=$(echo $cpf | wc -w); [ "$n" -eq 2 ] || note "expected exactly 2 cpufreq cdevs, got $n"
# --- 2. per CPU-side zone: trips + cdev linkage ---
for z in $D/thermal_zone*; do
  ty=$(cat "$z/type" 2>/dev/null) || continue
  case "$ty" in
    cpu0-thermal|cpu1-thermal|cpu2-thermal|cpu3-thermal|pwr-cluster-thermal) ;;
    *) continue;;
  esac
  echo "== zone $ty ($z) policy=$(cat $z/policy 2>/dev/null) temp=$(( $(cat $z/temp)/1000 ))C"
  # trips
  got=""
  for t in 0 1 2 3 4; do
    tp=$z/trip_point_${t}_temp; [ -e "$tp" ] || continue
    tm=$(( $(cat "$tp")/1000 )); tt=$(cat $z/trip_point_${t}_type)
    echo "   trip$t ${tm}C $tt"
    [ "$tm" = 70 ] && [ "$tt" = passive ] && got="${got}0"
    [ "$tm" = 80 ] && [ "$tt" = passive ] && got="${got}1"
    [ "$tm" = 90 ] && [ "$tt" = passive ] && got="${got}2"
  done
  echo "$got" | grep -q '012' || note "$ty: missing 70/80/90 passive trips (got '$got')"
  # cdev bindings: count, types per trip, distinctness
  cnt=0; t0=""; t1=""; t2=""
  for c in $z/cdev*; do
    [ -e "$c" ] || continue
    cty=$(cat "$c/type"); tp=$(cat "$c/trip_point"); ms=$(cat "$c/max_state")
    echo "   $(basename $c) -> $cty trip=$tp max=$ms cur=$(cat $c/cur_state)"
    case "$cty" in cpufreq-*) ;; *) note "$ty: non-cpufreq cdev bound ($cty)";; esac
    cnt=$((cnt+1))
    case "$tp" in 0) t0="$t0 $cty";; 1) t1="$t1 $cty";; 2) t2="$t2 $cty";; esac
  done
  echo "   bindings=$cnt"
  # exactly 2 distinct cpufreq cdevs at each trip
  for trip in 0 1 2; do
    eval "lst=\$t$trip"
    n=$(echo $lst | wc -w); u=$(echo $lst | tr ' ' '\n' | sort -u | grep -c .)
    [ "$n" -eq 2 ] && [ "$u" -eq 2 ] || note "$ty: trip$trip should bind 2 distinct cpufreq cdevs (got n=$n distinct=$u: $lst)"
  done
done
echo; [ "$fail" -eq 0 ] && echo "VERDICT: PASS (static binding: both OSM cpufreq cdevs bound at 70/80/90C in all five CPU-side zones)" || echo "VERDICT: FAIL"
EOF
```

### Tier 1 pass criteria (all must hold)
- **P1** exactly two `cpufreq-*` cooling devices exist; their `max_state` are 20 and 27 (the two OSM policies), and both are at `cur_state 0` at idle (~45–49 °C) with no load.
- **P2** each of `cpu0-thermal`, `cpu1-thermal`, `cpu2-thermal`, `cpu3-thermal`, `pwr-cluster-thermal` exposes exactly **6** cdev bindings = the two cpufreq cdevs × trips {0,1,2}.
- **P3** at **each** of trip0/1/2 the zone binds **two distinct** cpufreq-* cdevs (one per policy) — i.e. no zone binds only one policy, no zone binds a non-cpufreq cdev, no zone is empty.
- **P4** each zone's trips are `70 passive`, `80 passive`, `90 passive` (plus 110 °C critical); no zone reports a clamped/dropped map.
- **P5** `gpu-thermal` still binds `devfreq-*` (or the adreno cdev) — untouched by the CPU maps. (Sanity, not part of the 70 °C proof.)
- **P6** `aoss/cpuss0/cpuss1-thermal` carry no cpufreq cdev (hot-only trips, expected by design).

A **fail** on any of P1–P4 means the maps did not bind and must be diagnosed at the DTB level
(decoded `fdtoverlay`/`dtc` from the booted DTB: confirm the five `cooling-maps` nodes and the
`cooling-device = <&cpu4 …>, <&cpu0 …>` phandles survived the build, then check for a
`-EPROBE_DEFER`/`thermal: failed to bind` line in `dmesg`).

## 3. Tier 2 — functional proof (root): the maps actually drive the OSM DVFS

Proves the bindings are **live**: forcing the passive trips below the current zone temperature
engages both cdevs and drops `scaling_max_freq` on **both** policies; restoring the trips
releases both. This is the same technique already used on 2026-12-22 (single-map run: lowering
cpu3's trip to 45 °C took `cpufreq-cpu1` to state 26, policy1 max 2342400 → 345600 kHz).

```sh
# ---- as root, on the phone ----
Z=$(for z in /sys/class/thermal/thermal_zone*; do [ "$(cat $z/type)" = cpu3-thermal ] && echo $z; done)
echo "zone=$Z  policy=$(cat $Z/policy)  temp=$(( $(cat $Z/temp)/1000 ))C"
# baseline (idle): cdevs + both policies
echo "== baseline =="
for c in /sys/class/thermal/cooling_device*; do ty=$(cat $c/type); case "$ty" in cpufreq-*) echo "  $ty cur=$(cat $c/cur_state) max=$(cat $c/max_state)";; esac; done
for p in /sys/devices/system/cpu/cpufreq/policy*; do echo "  $(basename $p) cpus=$(cat $p/affected_cpus) scaling_max=$(cat $p/scaling_max_freq) cur=$(cat $p/scaling_cur_freq)"; done
# save + force all three passive trips below the current temp (use 40/45/50)
t0=$(cat $Z/trip_point_0_temp); t1=$(cat $Z/trip_point_1_temp); t2=$(cat $Z/trip_point_2_temp)
echo 40000 > $Z/trip_point_0_temp; echo 45000 > $Z/trip_point_1_temp; echo 50000 > $Z/trip_point_2_temp
sleep 8   # let the governor step
echo "== forced (trips 40/45/50) =="
for c in /sys/class/thermal/cooling_device*; do ty=$(cat $c/type); case "$ty" in cpufreq-*) echo "  $ty cur=$(cat $c/cur_state) max=$(cat $c/max_state)";; esac; done
for p in /sys/devices/system/cpu/cpufreq/policy*; do echo "  $(basename $p) scaling_max=$(cat $p/scaling_max_freq) cur=$(cat $p/scaling_cur_freq)"; done
# restore trips, let it release
echo $t0 > $Z/trip_point_0_temp; echo $t1 > $Z/trip_point_1_temp; echo $t2 > $Z/trip_point_2_temp
sleep 8
echo "== restored =="
for c in /sys/class/thermal/cooling_device*; do ty=$(cat $c/type); case "$ty" in cpufreq-*) echo "  $ty cur=$(cat $c/cur_state)";; esac; done
```

### Tier 2 pass criteria
- **F1** at baseline (idle ~45–49 °C, trips at 70/80/90) both cpufreq cdevs are `cur_state 0` and both policies' `scaling_max_freq` are at their uncapped maxima (little 1824000, big 2342400 — per the 2026-12-22 measurement).
- **F2** after forcing the trips to 40/45/50: **both** cpufreq cdevs' `cur_state > 0` **and** **both** policies' `scaling_max_freq` drop below their baseline max. This proves the 70 °C maps (now crossed) drive the OSM DVFS on **both** policies, not one.
- **F3** the big-policy cdev reaches `cur_state ≥ 8` (map1 engaged; window [8,18]) and the little-policy cdev reaches `cur_state ≥ 6` (map1 [6,13]) — proving more than one step is bound (the stepped map, not just the single 70 °C step).
- **F4** after restoring the trips, both cdevs return to `cur_state 0` and both `scaling_max_freq` return to baseline (throttle releases — hysteresis behaves).
- **F5** if `cat $Z/policy` reads `user_space`, the governor will not auto-drive and F2–F4 are **invalid** — the zone must be on `step_wise`/`fair_share` (or the test repeated after setting `echo step_wise > $Z/policy`).

If F2 fails but P1–P4 pass, the bindings exist but the governor is not stepping them — check
`$Z/policy`, `CONFIG_THERMAL_GOV_STEP_WISE`, and the `contribution = <50>` / `weighted`-governor
interaction. If only one policy throttles, the cpu representative for the other (cpu4 or cpu0)
resolves to the wrong cluster — re-derive `affected_cpus` per policy and fix the DTS phandle.

## 4. Tier 3 — real 70 °C crossing under load (unprivileged, optional, needs a charged pack)

`tools/thermal-soak.sh soak` (mirror in this card workspace) drives 8 self-limiting spinners,
samples every 2 s, and aborts on zone ≥ 90 °C / battery > 45 °C / cap < 15 % / V < 3.50 V. Its
summary prints `time_to_first_cpufreq_throttle_s`, `time_to_cpu_zone_70C_s`, and the stable
frequency over the last 120 s.

```sh
sh tools/thermal-soak.sh soak /tmp/soak.csv   # DURATION=600 SAMPLE=2 SPIN=8 by default
# or bounded, to keep the pack safe: DURATION=180 SPIN=8 sh tools/thermal-soak.sh soak /tmp/soak.csv
```

### Tier 3 pass criteria (the "proven under real heat" claim)
- **S1** some CPU zone (`cpu[0-3]-thermal`) crosses ≥ 70 °C during the run → `time_to_cpu_zone_70C_s` is a number (not `none`).
- **S2** at least one cpufreq cdev leaves `cur_state 0` before the run ends → `time_to_first_cpufreq_throttle_s` is a number, and **both** cpufreq cdevs step at some point (the CSV `cdev_cpufreq-*` columns both go > 0).
- **S3** `policy*_max` columns drop below their idle maxima while the zone is hot (the OSM DVFS follows the cdev), and recover toward baseline as it cools.
- **S4** the run ends by completion (or a clean limit abort) and no hard power event. The 10-minute duration claim needs a charged pack; if the pack cannot sustain it, S1–S3 in a shorter run still prove the binding, and the duration claim stays open.

## 5. Failure modes and where to look
| Symptom | Likely cause | Where to look |
|---|---|---|
| P2/P3 fail: zone has < 6 bindings or one cdev | map phandle resolves to a cluster with no live policy, or the DTS map was dropped | `dmesg \| grep -i thermal`, decoded DTB (`dtc -I dtb -O dts /sys/firmware/fdt`), `CONFIG_THERMAL_OF` |
| P1 fail: not exactly two cpufreq cdevs | OSM/cpufreq-dt not fully up, or `qcom,osm-no-tz` missing | `dmesg` OSM init line (`qcom-clk-cpu-osm-sdm660 … enabled`), `cpufreq` DT node, 0004/0005 patches |
| P4 fail: trips not 70/80/90 passive | old single-map `0006` DTB booted instead of PR #73 | confirm the booted DTB has the stepped map; check the kernel patch series actually applied |
| F2 fail after P1–P4 pass | governor is `user_space`, or `weighted`-governor ignores `contribution` | `$Z/policy`, `CONFIG_THERMAL_GOV_*`, governor modules |
| F3 fail: one policy never throttles | cpu representative (cpu4 or cpu0) resolves to the wrong cluster | `affected_cpus` per policy vs `cpu-map` in the DTB; fix the phandle |
| S4 hard power event | pack too low / port too weak | charge first (≥ 15 %, ≥ 3.55 V); it is a pack issue, not a thermal-map issue |

## 6. Summary of the verdict
`VERDICT: PASS` for the binding requires **P1–P4** (static) **and F1–F4** (functional).
P5–P6 are sanity guards; S1–S3 are the real-heat confirmation (S4 records the soak safety).
Any fail prints the offending zone/cdev and the measured values, so the next turn can fix the
DTS or the kernel config rather than re-derive the whole thing.
