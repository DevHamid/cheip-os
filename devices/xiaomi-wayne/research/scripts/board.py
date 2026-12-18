#!/usr/bin/env python3
"""board.py: file-based Kanban for the two-board factory line (markdown cards in column folders).

  python3 scripts/board.py init [--board-dir board]
  python3 scripts/board.py from-results RESULTS.tsv [--board-dir board]   # parity-check output -> cards on board 1 backlog
  python3 scripts/board.py move CARD_ID COLUMN [--waive "reason"]         # COLUMN = number or name part, e.g. 04 or ready
  python3 scripts/board.py qc TICKET_ID --image SHA --commit HASH         # Orchestrator: create QC card on board 2
  python3 scripts/board.py qc-result QC_ID pass|fail|human                # Orchestrator: file QC verdict (moves QC card)
  python3 scripts/board.py lease grant|release|show [HOLDER] [PURPOSE]    # only one worker may hold the phone
  python3 scripts/board.py status                                         # counts + first-pass yield

Rules enforced: a board-1 card cannot enter 06-closed unless its latest QC card is in 03-passed
(or --waive "reason" is given, which is logged on the card).
Mirror the same boards in GitHub Projects/Linear if you prefer; the card format is plain markdown.
"""
import argparse, os, sys, glob, shutil, datetime

B1, B2 = "linux-wayne-mainline", "QC-linux-wayne"
COLS = {
    B1: ["00-backlog", "01-ready", "02-in-progress", "03-blocked-needs-human",
         "04-fix-done-awaiting-qc", "05-rework", "06-closed"],
    B2: ["00-incoming", "01-in-test", "02-needs-human-step", "03-passed", "04-failed", "05-reported"],
}
# check-id prefix -> (station, order, label, level)   order follows AGENT-RUNBOOK section 3
GROUPS = {
    "device": ("S0 Boot/Identity", 1, "Device identity and boot", "L2"),
    "display": ("S1 Display/Input", 1, "Display and backlight", "L2"),
    "usb": ("S1 Display/Input", 1, "USB gadget controller", "L2"),
    "fw": ("S1 Display/Input", 2, "Firmware loading", "L1"),
    "touch": ("S1 Display/Input", 3, "Touch screen", "L2"),
    "buttons": ("S1 Display/Input", 3, "Buttons", "L2"),
    "wifi": ("S2 Connectivity", 4, "Wi-Fi", "L2"),
    "bt": ("S2 Connectivity", 4, "Bluetooth", "L2"),
    "cell": ("S3 Cellular", 5, "Cellular (modem, registration, data)", "L2"),
    "audio": ("S4 Audio/Haptics", 6, "Speaker and microphone", "L2"),
    "vibra": ("S4 Audio/Haptics", 6, "Vibration", "L2"),
    "gpu": ("S8 GPU", 7, "GPU", "L2"),
    "sensor": ("S5 Sensors", 8, "Light, proximity, accel, gyro, compass", "L2"),
    "cpu": ("S7 Power/Thermal", 9, "CPU frequency and idle", "L2"),
    "thermal": ("S7 Power/Thermal", 9, "Thermal", "L2"),
    "suspend": ("S7 Power/Thermal", 9, "Suspend/resume", "L2"),
    "rtc": ("S7 Power/Thermal", 9, "RTC", "L2"),
    "camera": ("S6 Camera/Flash/Bio", 10, "Camera", "L2"),
    "flash": ("S6 Camera/Flash/Bio", 10, "Rear and front LED flash", "L2"),
    "charge": ("S7 Power/Thermal", 11, "Charging port (SAFETY: L3 for limits)", "L3"),
    "battery": ("S7 Power/Thermal", 11, "Battery/fuel gauge (SAFETY: L3 for limits)", "L3"),
    "bio": ("S6 Camera/Flash/Bio", 12, "Fingerprint and face unlock", "L2"),
    "volte": ("S3 Cellular", 12, "VoLTE", "L2"),
    "dmesg": ("S9 Line QC", 99, "Kernel log health", "L0"),
    "probe": ("S9 Line QC", 99, "Deferred probes", "L0"),
}

def now(): return datetime.datetime.now().strftime("%Y-%m-%d %H:%M")

def read_card(path):
    txt = open(path).read()
    meta, body = {}, txt
    if txt.startswith("---\n"):
        head, _, body = txt[4:].partition("\n---\n")
        for ln in head.splitlines():
            if ":" in ln:
                k, v = ln.split(":", 1); meta[k.strip()] = v.strip()
    return meta, body

def write_card(path, meta, body):
    head = "\n".join(f"{k}: {v}" for k, v in meta.items())
    open(path, "w").write(f"---\n{head}\n---\n{body}")

def all_cards(bd):
    for b in (B1, B2):
        for c in COLS[b]:
            for p in sorted(glob.glob(os.path.join(bd, b, c, "*.md"))):
                yield b, c, p

def find(bd, cid):
    for b, c, p in all_cards(bd):
        if os.path.basename(p)[:-3] == cid:
            return b, c, p
    sys.exit(f"card not found: {cid}")

def next_ticket(bd):
    n = 0
    for b, c, p in all_cards(bd):
        name = os.path.basename(p)
        if name.startswith("WAY-"):
            try: n = max(n, int(name[4:7]))
            except ValueError: pass
    return f"WAY-{n+1:03d}"

def col_name(board, key):
    for c in COLS[board]:
        if key == c or key == c[:2] or key in c[3:]:
            return c
    sys.exit(f"unknown column '{key}' for board {board}: {COLS[board]}")

def cmd_init(a):
    for b in COLS:
        for c in COLS[b]:
            d = os.path.join(a.board_dir, b, c); os.makedirs(d, exist_ok=True)
            open(os.path.join(d, ".gitkeep"), "a").close()
    open(os.path.join(a.board_dir, "DEVICE-LEASE.md"), "w").write("holder: none\nsince: -\npurpose: -\n")
    print("boards created under", a.board_dir)

def cmd_from_results(a):
    open_groups = {}
    for b, c, p in all_cards(a.board_dir):
        if b == B1 and c != "06-closed":
            open_groups[read_card(p)[0].get("group")] = os.path.basename(p)
    rows = {}
    for ln in open(a.results):
        parts = ln.rstrip("\n").split("\t")
        if len(parts) >= 3 and parts[1] in ("FAIL", "WARN"):
            rows.setdefault(parts[0].split(".")[0], []).append(parts)
    made = 0
    for g, items in sorted(rows.items(), key=lambda kv: GROUPS.get(kv[0], ("?", 50))[1]):
        if g in open_groups:
            print(f"skip {g}: open card {open_groups[g]}"); continue
        st, order, label, lvl = GROUPS.get(g, ("S9 Line QC", 50, g, "L2"))
        tid = next_ticket(a.board_dir)
        sev = "high" if any(i[1] == "FAIL" for i in items) else "low"
        meta = {"id": tid, "title": label, "board": B1, "group": g, "station": st, "order": order,
                "level": lvl, "severity": sev, "status": "00-backlog", "depends_on": "",
                "assignee": "", "round": 0, "created": now()}
        tbl = "\n".join(f"| `{i[0]}` | {i[1]} | {i[2]} |" for i in items)
        body = f"""
## Failing checks (from {os.path.basename(os.path.dirname(os.path.abspath(a.results)))})
| Check | Status | Detail |
|---|---|---|
{tbl}

## Acceptance (what QC will verify)
- Every check above reports PASS in a fresh `parity-check.sh --baseline ./baseline` run on a fresh boot of the delivered image
- No new FAIL anywhere else (regression)
- Human steps for the matching tiles in CHECKLIST.md B, done by the operator, recorded in the QC report
- Level L{lvl[1:]} rules in AGENT-RUNBOOK.md section 1 respected (L3 needs written human approval)

## Playbook
See the rows for these check IDs in AGENT-RUNBOOK.md section 4.

## Fix report (filled by the fix worker; use templates/fix-report.md)

## Orchestrator log
- {now()} created from results
"""
        write_card(os.path.join(a.board_dir, B1, "00-backlog", tid + ".md"), meta, body); made += 1
        print("created", tid, "-", label, f"[{sev}, {st}]")
    print(f"{made} card(s) created")

def latest_qc(bd, ticket):
    best = None
    for b, c, p in all_cards(bd):
        if b == B2:
            m = read_card(p)[0]
            if m.get("ticket") == ticket:
                r = int(m.get("round", 0))
                if not best or r > best[0]: best = (r, c, p)
    return best

def cmd_move(a):
    b, c, p = find(a.board_dir, a.card)
    dest = col_name(b, a.column)
    meta, body = read_card(p)
    if b == B1 and dest == "06-closed":
        q = latest_qc(a.board_dir, a.card)
        if not (q and q[1] in ("03-passed", "05-reported") and meta.get("last_qc") == "pass"):
            if not a.waive:
                sys.exit(f"REFUSED: {a.card} has no passing QC. Use qc / qc-result first, or --waive 'reason' (human-approved).")
            body += f"\n- {now()} CLOSED WITH WAIVER: {a.waive}\n"
    meta["status"] = dest
    if dest == "02-in-progress" and b == B1: meta["round"] = int(meta.get("round", 0)) + 1
    body += f"- {now()} moved {c} -> {dest}\n"
    nd = os.path.join(a.board_dir, b, dest); os.makedirs(nd, exist_ok=True)
    os.remove(p); write_card(os.path.join(nd, a.card + ".md"), meta, body)
    print(f"{a.card}: {c} -> {dest}")

def cmd_qc(a):
    b, c, p = find(a.board_dir, a.ticket)
    if b != B1: sys.exit("qc expects a board-1 ticket id")
    meta, body = read_card(p)
    q = latest_qc(a.board_dir, a.ticket); rnd = (q[0] + 1) if q else 1
    qid = f"QC-{a.ticket}-r{rnd}"
    qm = {"id": qid, "title": "QC: " + meta["title"], "board": B2, "ticket": a.ticket, "round": rnd,
          "image": a.image, "commit": a.commit, "station": meta["station"], "status": "00-incoming", "created": now()}
    checks = body.split("## Failing checks")[1].split("## Acceptance")[0] if "## Failing checks" in body else ""
    qbody = f"""
## Under test
Ticket {a.ticket} ({meta['title']}), image/commit above. Fix report: reports/{a.ticket}/fix-r{rnd}/

## Checks that must now PASS
{checks.strip()}

## Independence rules (QC worker)
1. You did not write this fix. Do not read the fix report's conclusions until your own results are saved.
2. Boot the image given above fresh (`fastboot boot`, no flashing). Record `uname -r` and the image hash.
3. Run `parity-check.sh --baseline ./baseline --active` into reports/{a.ticket}/qc-r{rnd}/ and the full regression (all other IDs must not get worse than the last accepted run).
4. For tiles with MANUAL steps, ask the human operator the exact question and record the answer verbatim.
5. Flaky = fails once in three runs: that is a FAIL. Need 3/3 PASS for hardware-timing checks (Wi-Fi, modem, audio, sensors).
6. You may not edit code, DT, config or firmware. Only report.

## QC report (use templates/qc-report.md)
"""
    write_card(os.path.join(a.board_dir, B2, "00-incoming", qid + ".md"), qm, qbody)
    meta["status"] = "04-fix-done-awaiting-qc"; meta["last_qc"] = "pending"
    nd = os.path.join(a.board_dir, B1, "04-fix-done-awaiting-qc"); os.makedirs(nd, exist_ok=True)
    os.remove(p); write_card(os.path.join(nd, a.ticket + ".md"), meta, body + f"- {now()} QC card {qid} created\n")
    print("created", qid)

def cmd_qc_result(a):
    b, c, p = find(a.board_dir, a.qc)
    if b != B2: sys.exit("qc-result expects a QC card id")
    meta, body = read_card(p)
    dest = {"pass": "03-passed", "fail": "04-failed", "human": "02-needs-human-step"}[a.verdict]
    meta["status"] = dest; body += f"- {now()} verdict {a.verdict}\n"
    os.remove(p); nd = os.path.join(a.board_dir, B2, dest); os.makedirs(nd, exist_ok=True)
    write_card(os.path.join(nd, a.qc + ".md"), meta, body)
    if a.verdict in ("pass", "fail"):
        tb, tc, tp = find(a.board_dir, meta["ticket"]); tm, tbody = read_card(tp)
        tm["last_qc"] = a.verdict
        if a.verdict == "fail":
            tm["status"] = "05-rework"; os.remove(tp)
            nd = os.path.join(a.board_dir, B1, "05-rework"); os.makedirs(nd, exist_ok=True)
            tp = os.path.join(nd, meta["ticket"] + ".md")
            tbody += f"- {now()} QC FAIL ({a.qc}); see reports/{meta['ticket']}/qc-r{meta['round']}/\n"
        write_card(tp, tm, tbody)
        print(f"{meta['ticket']}: last_qc={a.verdict}" + (" -> 05-rework" if a.verdict == "fail" else " (Orchestrator may close it)"))
    else: print(f"{a.qc}: waiting for human operator")

def cmd_lease(a):
    f = os.path.join(a.board_dir, "DEVICE-LEASE.md")
    cur = open(f).read() if os.path.exists(f) else "holder: none\n"
    holder = [l.split(":", 1)[1].strip() for l in cur.splitlines() if l.startswith("holder:")][0]
    if a.action == "show": print(cur.strip()); return
    if a.action == "grant":
        if holder != "none": sys.exit(f"REFUSED: phone is held by '{holder}'. Release first.")
        if not a.holder: sys.exit("grant needs HOLDER")
        open(f, "w").write(f"holder: {a.holder}\nsince: {now()}\npurpose: {a.purpose or '-'}\n"); print("granted to", a.holder)
    else:
        open(f, "w").write("holder: none\nsince: -\npurpose: -\n"); print("released")

def cmd_status(a):
    for b in (B1, B2):
        print(f"\n{b}")
        for c in COLS[b]:
            n = len(glob.glob(os.path.join(a.board_dir, b, c, "*.md")))
            print(f"  {c:28s} {n}")
    r1 = {}
    for b, c, p in all_cards(a.board_dir):
        if b == B2 and c in ("03-passed", "04-failed"):
            m = read_card(p)[0]
            if m.get("round") == "1": r1[m["ticket"]] = (c == "03-passed")
    if r1: print(f"\nFirst-pass yield: {sum(r1.values())}/{len(r1)} = {100*sum(r1.values())//len(r1)}%")
    else: print("\nFirst-pass yield: no completed QC yet")

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--board-dir", default="board")
    sp = ap.add_subparsers(dest="cmd", required=True)
    sp.add_parser("init")
    x = sp.add_parser("from-results"); x.add_argument("results")
    x = sp.add_parser("move"); x.add_argument("card"); x.add_argument("column"); x.add_argument("--waive")
    x = sp.add_parser("qc"); x.add_argument("ticket"); x.add_argument("--image", required=True); x.add_argument("--commit", required=True)
    x = sp.add_parser("qc-result"); x.add_argument("qc"); x.add_argument("verdict", choices=["pass", "fail", "human"])
    x = sp.add_parser("lease"); x.add_argument("action", choices=["grant", "release", "show"]); x.add_argument("holder", nargs="?"); x.add_argument("purpose", nargs="?")
    sp.add_parser("status")
    a = ap.parse_args()
    {"init": cmd_init, "from-results": cmd_from_results, "move": cmd_move, "qc": cmd_qc,
     "qc-result": cmd_qc_result, "lease": cmd_lease, "status": cmd_status}[a.cmd](a)

if __name__ == "__main__": main()
