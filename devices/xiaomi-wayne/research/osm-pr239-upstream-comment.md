# Draft comment for sdm660-mainline/linux#239

To: Kulesha Evgeniy (PR author; `0004-clk-qcom-sdm660-cpu-osm-driver.patch:1628-1654`; inventory `OSM-PR239-INVENTORY.md:25-39`)

> Thanks for the OSM work. We rebased all 21 PR commits cleanly onto `v7.2.15-sdm660` with no conflicts (`OSM-PR239-INVENTORY.md:3-9`). On Xiaomi Mi 6X/wayne (SDM660), the port-image CI build completed successfully in run **50697121748**, and inspection of that run's produced `boot.img` kernel found the OSM driver's compatible string and driver strings, confirming it is built in (`OSM-PR239-INVENTORY.md:127-158`; run **50697121748**).
>
> One integration requirement: the driver probe refuses to proceed without `qcom,osm-no-tz` because only the no-TZ initialization path is implemented (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2711-2727`; inventory `OSM-PR239-INVENTORY.md:38`; run **50697121748** built the patched wayne tree). PR #239 adds this property for whyred, while our wayne port supplies it in `kernel/0005-wayne-osm-no-tz.patch` (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:684-695`; `0005-wayne-osm-no-tz.patch:17-28`; inventory `OSM-PR239-INVENTORY.md:92-94`; run **50697121748**).
>
> We found no CPR/CPRh driver in the tree, and PR #239 does not add one. The OSM driver instead reads open-loop voltage values from static DT corner arrays, described as CPR corner ceilings rather than measured voltages (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2425-2428,2558-2564,2608`; inventory `OSM-PR239-INVENTORY.md:77-83`; run **50697121748** built this OSM tree). Hardware DVFS numbers are still pending: the phone is unreachable, so we have not measured on-device frequency changes (`OSM-PR239-INVENTORY.md:143-158`; run **50697121748** is image/build evidence only, not a device test).
