#!/bin/sh
# Interrupt/clock evidence during one streaming attempt.
mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "== interrupts before (camss/cci/ispif/csid/csiphy)"
grep -iE 'camss|cci|ispif|csid|csiphy|vfe' /proc/interrupts > /tmp/irq-before.txt; cat /tmp/irq-before.txt
echo "== clk rates (camss) before"
for c in camss_csi0_ahb camss_csi0phy camss_csid camss_ispif_ahb camss_vfe0_ahb camss_vfe0; do
	r=$(cat /sys/kernel/debug/clk/$c/clk_rate 2>/dev/null); e=$(cat /sys/kernel/debug/clk/$c/clk_enable_count 2>/dev/null)
	printf '  %-18s rate=%-12s en=%s\n' "$c" "$r" "$e"
done
echo "== start one-frame capture in background"
( timeout 20 v4l2-ctl -d /dev/video0 --set-fmt-video=width=4032,height=3016,pixelformat=pRAA \
	--stream-mmap=1 --stream-count=1 --stream-to=/tmp/cam/frame-probe.raw > /tmp/cam/capture-probe.txt 2>&1 ) &
BG=$!
sleep 6
echo "== interrupts during"
grep -iE 'camss|cci|ispif|csid|csiphy|vfe' /proc/interrupts > /tmp/irq-during.txt; cat /tmp/irq-during.txt
echo "== clk rates (camss) during"
for c in camss_csi0_ahb camss_csi0phy camss_csid camss_ispif_ahb camss_vfe0_ahb camss_vfe0; do
	r=$(cat /sys/kernel/debug/clk/$c/clk_rate 2>/dev/null); e=$(cat /sys/kernel/debug/clk/$c/clk_enable_count 2>/dev/null)
	printf '  %-18s rate=%-12s en=%s\n' "$c" "$r" "$e"
done
echo "== regs: sensor streaming state"; v4l2-ctl -d /dev/v4l-subdev17 --get-subdev-fmt pad=0 2>&1
wait $BG
echo "== capture output"; cat /tmp/cam/capture-probe.txt; ls -l /tmp/cam/frame-probe.raw 2>&1
echo "== dmesg camss"; dmesg | grep -iE 'camss|vfe|csid|csiphy|ispif|imx486' | tail -15
echo "== clk tree names containing camss"; ls /sys/kernel/debug/clk/ 2>/dev/null | grep -iE 'camss|csi|vfe|ispif' | tr '\n' ' '; echo
