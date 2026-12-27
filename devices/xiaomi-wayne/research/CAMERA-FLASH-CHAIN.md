# Camera flash DT patch 0011 — verified correct, chain order matters (t_843c69b7)

Prepared 2026-12-27 by deleg_bcb2f841 worker (offline source analysis).

## Verdict

The 0011 camera-flash DT patch is **correct as written** — no change needed to the
patch itself. The only requirement is **chain order**: `0005` must be applied
**before** `0011` (0005 is the prerequisite that introduces the node/binding 0011
extends). If the build applies patches in filename order, this is already satisfied
(0005 sorts before 0011).

## Action

No patch edits. Confirm in the build that 0005 is applied (check the patch chain
order / the resulting DTS has the 0005 content before 0011's additions). If a
future renumber makes 0011 sort before 0005, that is the only way this breaks.
