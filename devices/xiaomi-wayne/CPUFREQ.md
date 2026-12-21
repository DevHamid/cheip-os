# CPU frequency scaling on the Mi 6X — OSM PR #239 evaluation

Status: **kernel and image verified; on-device DVFS measurement pending.** PR #239 was rebased cleanly onto `v7.2.15-sdm660`: all 21 commits applied with no conflicts (rebase inventory, `OSM-PR239-INVENTORY.md:3-9`; port CI run **50697121748**, final result at `OSM-PR239-INVENTORY.md:127-130`).

## What is verified

- The wayne port carries the OSM driver as `kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch`; its config enables `CONFIG_SDM_CPU_OSM_660=y` (`config-additions:53-57`; inventory `OSM-PR239-INVENTORY.md:87-94`). The successful port-image build was run **50697121748** (`OSM-PR239-INVENTORY.md:127-140`).
- The resulting boot image contains the built-in OSM driver, not merely a successful build: the uncompressed kernel contained the OSM compatible string, driver name, and no-TZ requirement string. The boot image hash matched the run log (`OSM-PR239-INVENTORY.md:143-158`; run **50697121748**).
- Probe requires `qcom,osm-no-tz`; the wayne-specific property is supplied by `kernel/0005-wayne-osm-no-tz.patch` (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2711-2727`; `0005-wayne-osm-no-tz.patch:3-15,25-28`; inventory `OSM-PR239-INVENTORY.md:92-94`; run **50697121748** built the wayne port tree).
- PR #239 does not add CPR/CPRh support. Voltage is open-loop, read from static DT corner values; the DT comments identify these as CPR corner ceilings, not measured values (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2425-2428,2558-2564,2608`; inventory `OSM-PR239-INVENTORY.md:77-83`; run **50697121748** built this OSM tree).

## What remains unverified

No on-device DVFS measurement is claimed. Hardware behavior and frequency changes remain unverified because the phone is currently unreachable; the successful CI artifact proves the driver is present, not that OSM operates correctly on the device (`OSM-PR239-INVENTORY.md:143-158`; run **50697121748**). Revisit this only when the phone is reachable and can be tested.
