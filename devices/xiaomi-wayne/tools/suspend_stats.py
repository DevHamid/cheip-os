#!/usr/bin/env python3
"""Parse /sys/kernel/debug/suspend_stats.

usage:
    python3 tools/suspend_stats.py [FILE]        # human-readable key: value
    python3 tools/suspend_stats.py --json [FILE] # JSON object
    python3 tools/suspend_stats.py --self-test   # check bundled fixture

With no FILE and no piped stdin, reads /sys/kernel/debug/suspend_stats.
Extracts success/fail counts, last_failed_dev, last_failed_errno,
last_failed_step and the per-step failed_* counters.
"""
import argparse
import json
import os
import sys

STEPS = [
    "failed_freeze",
    "failed_prepare",
    "failed_suspend",
    "failed_suspend_late",
    "failed_suspend_noirq",
    "failed_resume",
    "failed_resume_early",
    "failed_resume_noirq",
]


def parse(text):
    """Return dict with top-level counters, failure info and per-step counters."""
    stats = {
        "success": None,
        "fail": None,
        "last_failed_dev": None,
        "last_failed_errno": None,
        "last_failed_step": None,
        "steps": {name: None for name in STEPS},
    }
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line == "failures:" or ":" not in line:
            continue
        key, val = line.split(":", 1)
        key = key.strip()
        val = val.strip()
        if key in ("success", "fail"):
            stats[key] = _int(val, key)
        elif key == "last_failed_errno":
            stats[key] = _int(val, key)
        elif key in ("last_failed_dev", "last_failed_step"):
            stats[key] = val or None
        elif key in STEPS:
            stats["steps"][key] = _int(val, key)
    if stats["success"] is None or stats["fail"] is None:
        raise ValueError("missing success/fail counters (not suspend_stats?)")
    return stats


def _int(val, key):
    try:
        return int(val)
    except ValueError:
        raise ValueError(f"{key}: not an integer: {val!r}") from None


def format_text(stats):
    out = [
        f"success: {stats['success']}",
        f"fail: {stats['fail']}",
        f"last_failed_dev: {stats['last_failed_dev'] if stats['last_failed_dev'] is not None else 'none'}",
        f"last_failed_errno: {stats['last_failed_errno'] if stats['last_failed_errno'] is not None else 'none'}",
        f"last_failed_step: {stats['last_failed_step'] if stats['last_failed_step'] is not None else 'none'}",
    ]
    for name in STEPS:
        val = stats["steps"][name]
        out.append(f"{name}: {val if val is not None else 'none'}")
    return "\n".join(out)


def self_test():
    here = os.path.dirname(os.path.abspath(__file__))
    fixture = os.path.join(here, "suspend_stats.sample")
    with open(fixture, encoding="utf-8") as f:
        got = parse(f.read())
    expected = {
        "success": 12,
        "fail": 2,
        "last_failed_dev": "1c0c000.qcom,qup_uart",
        "last_failed_errno": -16,
        "last_failed_step": "suspend",
        "steps": {name: 0 for name in STEPS},
    }
    expected["steps"]["failed_suspend"] = 2
    checks = [("fixture", got, expected)]

    clean = parse("success: 7\nfail: 0\n" + "".join(f"{s}: 0\n" for s in STEPS) + "failures:\n")
    checks.append((
        "clean stats (no failure detail)",
        clean,
        {
            "success": 7,
            "fail": 0,
            "last_failed_dev": None,
            "last_failed_errno": None,
            "last_failed_step": None,
            "steps": {name: 0 for name in STEPS},
        },
    ))

    ok = True
    for label, actual, want in checks:
        if actual == want:
            print(f"PASS {label}")
        else:
            ok = False
            print(f"FAIL {label}")
            print(f"  expected: {want}")
            print(f"  actual:   {actual}")
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("path", nargs="?", help="suspend_stats file, or - for stdin")
    ap.add_argument("--json", action="store_true", help="output JSON")
    ap.add_argument("--self-test", action="store_true", help="verify against bundled fixture")
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    path = args.path
    if path is None:
        path = "/sys/kernel/debug/suspend_stats" if sys.stdin.isatty() else "-"
    try:
        if path == "-":
            text = sys.stdin.read()
        else:
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read()
    except OSError as e:
        print(f"suspend_stats: cannot read {path}: {e}", file=sys.stderr)
        return 1

    try:
        stats = parse(text)
    except ValueError as e:
        print(f"suspend_stats: {e}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(stats, indent=2, sort_keys=True))
    else:
        print(format_text(stats))
    return 0


if __name__ == "__main__":
    sys.exit(main())
