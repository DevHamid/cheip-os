#!/bin/sh
echo "== camss power-domains (u32 cells)"; od -An -tu4 /proc/device-tree/soc@0/camss@ca00020/power-domains 2>&1
echo "== sensor node DT props"; ls /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/ 2>&1 | tr '\n' ' '; echo
echo "-- link-frequencies"; od -An -tu4 /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/link-frequencies 2>&1
echo "-- data-lanes"; od -An -tu4 /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/data-lanes 2>&1
echo "-- clocks"; od -An -tu4 /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/clocks 2>&1
echo "-- clock-names"; tr '\0' ' ' < /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/clock-names 2>&1; echo
echo "-- clock-frequency"; od -An -tu4 /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/clock-frequency 2>&1
echo "-- supplies"; ls /proc/device-tree/soc@0/cci@ca0c000/i2c-bus@1/camera@10/ | grep -i supply
echo "-- camss ports"; ls /proc/device-tree/soc@0/camss@ca00020/ports/ 2>&1 | tr '\n' ' '; echo
echo "== subdev17 controls"; v4l2-ctl -d /dev/v4l-subdev17 --list-ctrls 2>&1 | head -30
echo "== regulator state"; for r in /sys/class/regulator/*/; do n=$(cat $r/name 2>/dev/null); case "$n" in *cam*|cam*) echo "$n $(cat $r/state 2>/dev/null) $(cat $r/microvolts 2>/dev/null)";; esac; done
echo "== all cam regulators"; ls /sys/class/regulator/ | wc -l; grep -l . /sys/class/regulator/*/name 2>/dev/null | head -3
