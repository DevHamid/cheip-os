#!/bin/sh
# wayne-sim-status — read-only per-slot SIM inventory for the Xiaomi Mi 6X (wayne).
#
# WHY THIS EXISTS (root cause: devices/xiaomi-wayne/research/DUAL-SIM-ROOTCAUSE.md,
# level-0 probe: devices/xiaomi-wayne/research/dualsim-probe-2026-12-30.md):
#   The MPSS.AT.3.1 SDM660 firmware rejects UIM Get Slot Status (0x0046) with
#   QMI error 94 'NotSupported', so ModemManager exposes ONE SIM and leaves
#   SimSlots=[] — but `--uim-get-card-status` DOES report both physical slots,
#   their card state and their USIM/ISIM applications. This helper turns that
#   single read-only command into a stable per-slot inventory (card present?
#   app ready? which provisioning session points at which slot?), so the shell
#   or a future backend can enumerate "both SIMs" and track one subscription
#   per SIM without touching anything ModemManager cannot see.
#
# STRICTLY READ-ONLY: it runs exactly two qmicli reads
# (`--uim-get-card-status` and `--nas-get-serving-system`). It never writes to
# the modem, never changes provisioning sessions (that is wayne-sim-switch's
# job) and never touches EFS.
#
# USAGE:
#   wayne-sim-status              human-readable per-slot inventory
#   wayne-sim-status --json       same as one JSON object (for the shell UI)
#
# Exit codes:
#   0 = got card status
#   2 = could not read the modem over QMI
#
# Privacy: any 15-20 digit run (ICCID/IMSI-shaped) in the raw output is
# masked before it is printed.

QMI_DEV="${QMI_DEV:-qrtr://0}"

mask() { sed -E 's/[0-9]{15,20}/<digits-hidden>/g'; }

raw="$(qmicli -d "$QMI_DEV" --uim-get-card-status 2>&1 | mask)" || { echo "error: cannot read $QMI_DEV" >&2; exit 2; }
case "$raw" in
  *"error:"*) echo "error: qmicli: $(printf '%s\n' "$raw" | tail -n1)" >&2; exit 2 ;;
esac

reg="$(qmicli -d "$QMI_DEV" --nas-get-serving-system 2>&1 | mask | \
       sed -n 's/.*Registration state: .\([a-z-]*\)..*/\1/p' | head -n1)"

# Normalize the qmicli transcript into "KEY value" lines so the awk below is
# trivial and portable (no quote or tab handling in regexes). The '.' in each
# sed expression eats one literal quote from the qmicli output; [[:space:]]*
# absorbs the qmicli indentation (tabs). Only these KEY lines are ever shown,
# so anything qmicli adds that we do not model (e.g. an ICCID/IMSI string)
# never reaches the output — the mask() above is defence in depth.
norm="$(printf '%s\n' "$raw" \
  | sed -n \
      -e 's/^[[:space:]]*Primary GW: *slot *.\([0-9]*\).*/PGW \1/p' \
      -e 's/^[[:space:]]*Primary GW:.*/PGW -/p' \
      -e 's/^[[:space:]]*Secondary GW: *slot *.\([0-9]*\).*/SGW \1/p' \
      -e 's/^[[:space:]]*Secondary GW:.*/SGW -/p' \
      -e 's/^[[:space:]]*Slot \[\([0-9]*\)\]:.*/SLOT \1/p' \
      -e 's/^[[:space:]]*Card state: *.\([a-zA-Z-]*\).*/CARD \1/p' \
      -e 's/^[[:space:]]*Application \[\([0-9]*\)\]:.*/APP \1/p' \
      -e 's/^[[:space:]]*Application type: *.\([a-zA-Z0-9 ()]*\).*/TYPE \1/p' \
      -e 's/^[[:space:]]*Application state: *.\([a-zA-Z-]*\).*/STATE \1/p')"

# ---- JSON mode -------------------------------------------------------------
if [ "$1" = "--json" ]; then
  printf '{\n'
  printf '%s\n' "$norm" | awk '
    /^PGW/ { if ($2 == "-") printf "  \"primary_gw_slot\": null,\n"; else printf "  \"primary_gw_slot\": %s,\n", $2 }
    /^SGW/ { if ($2 == "-") printf "  \"secondary_gw_slot\": null,\n"; else printf "  \"secondary_gw_slot\": %s,\n", $2 }
  '
  printf '  "registration": "%s",\n' "$reg"
  printf '  "qmi_device": "%s",\n' "$QMI_DEV"
  printf '  "slots": ['
  printf '%s\n' "$norm" | awk '
    function esc(s) { gsub(/"/, "\\\"", s); return s }
    function jstr(s) { return "\"" esc(s) "\"" }
    function close_slot(   apps2, n, parts, i, p) {
      # rebuild the apps JSON array from the accumulated app string
      apps2 = ""
      n = split(apps, parts, "\034")   # unit separator (never in qmicli text)
      for (i = 1; i <= n; i++) {
        split(parts[i], kv, "\036")
        a = kv[1]; ty = kv[2]; st = kv[3]
        if (apps2 != "") apps2 = apps2 ", "
        apps2 = apps2 "{\"n\": " a ", \"type\": " jstr(ty) ", \"state\": " jstr(st) "}"
      }
      if (slot != "") {
        if (printed > 0) printf ",\n"
        printf "{\"slot\": %s, \"card_state\": %s, \"apps\": [%s]}", slot, jstr(card), apps2
        printed++
      }
    }
    /^SLOT / { close_slot(); slot = $2; card = "unknown"; apps = "" }
    /^CARD / { sub(/^CARD /, ""); card = $0 }
    /^APP /  { appn = $2 }
    /^TYPE / { sub(/^TYPE /, ""); ty = $0 }
    /^STATE / {
      sub(/^STATE /, "")
      apps = apps (apps == "" ? "" : "\034") appn "\036" ty "\036" $0
    }
    END { close_slot() }
  ' | sed 's/^/    /'
  printf '\n  ]\n}\n'
  exit 0
fi

# ---- Human mode ------------------------------------------------------------
echo "wayne SIM inventory (read-only, $QMI_DEV)"
echo "registration: ${reg:-unknown}"
echo
echo "Provisioning sessions (the live subscriptions):"
printf '%s\n' "$norm" | awk '
  /^PGW/ { if ($2 == "-") print "  primary GW:   not provisioned"; else print "  primary GW:   slot " $2 " (active data/voice)" }
  /^SGW/ { if ($2 == "-") print "  secondary GW: not provisioned"; else print "  secondary GW: slot " $2 }
'
echo
echo "Slots (from UIM Get Card Status, NOT Get Slot Status):"
printf '%s\n' "$norm" | awk '
  function close_slot() { if (slot != "") { if (n++) print ""; printf "  slot %s: card %s", slot, card; printf "%s", apps } }
  /^SLOT / { close_slot(); slot = $2; card = "unknown"; apps = "" }
  /^CARD / { sub(/^CARD /, ""); card = $0 }
  /^APP /  { appn = $2 }
  /^TYPE / { sub(/^TYPE /, ""); ty = $0 }
  /^STATE / {
    sub(/^STATE /, "")
    apps = apps "\n    app " appn ": " ty " " $0
  }
  END { close_slot() }
'
echo
echo "See devices/xiaomi-wayne/research/dualsim-probe-2026-12-30.md for interpretation."
