# Hand-reviewed resolutions

`extract-a16-layer.py --materialize` merges each file 3-way (ancestor = the AOSP
tag the GrapheneOS release was built on, ours = LineageOS, theirs = GrapheneOS).
A file whose hunks overlap keeps conflict markers and is reported as
`MERGE:CONFLICT`; it is NOT copied into the layer.

This directory is the only place a human decision lives: a file placed here at
`<repo>/<path>` overwrites whatever the merge produced, and `make-layer.sh`
applies it last. Every file needs a line in `DECISIONS.md` saying which side won
each hunk and why - "it built" is not a reason.

The open set for the Android 13 base (GrapheneOS `2023100300` vs LineageOS
`lineage-20.0`) is listed in `DECISIONS.md`.
