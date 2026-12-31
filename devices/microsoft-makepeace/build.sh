#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Stage boot files for a BMA250E-equipped Lumia 640 XL (Makepeace).
set -efu
die() { echo "$*" >&2; exit 1; }
lte=no
if [ "${1-}" = --msm8926 ]; then
    lte=yes
    shift
fi
if [ "$#" -ne 2 ]; then
    echo "Usage: $0 [--msm8926] STOCK_BOOT_DIRECTORY NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi
name=qcom-msm8226-microsoft-makepeace.dtb
base=$1/xl/$name
conf=$1/extlinux/extlinux.conf
out=$2
dtb=$out/xl/$name

# Verify the hardware contract, allowing unrelated release changes.
cmp "$base" "$1/$name"
case $(fdtget -ts "$base" / compatible) in
    "microsoft,makepeace qcom,msm8226"|"microsoft,makepeace qcom,msm8926") ;;
    *) die "Expected a Microsoft Makepeace device tree" ;;
esac
expect() {
    value=$(fdtget -t "$1" "$base" "$2" "$3")
    [ "$value" = "$4" ] || die "Unexpected $2/$3 ($value)"
}
for cpu in 1 2 3; do
    node=/cpus/cpu@$cpu
    expect s "$node" enable-method microsoft,parking-protocol
    # The Lumia firmware parks each core in a separate 4 KiB mailbox.
    address=$(printf '%x' "$((0x301000 + cpu * 0x1000))")
    expect x "$node" cpu-release-addr "$address"
done

bus=/soc/i2c@f9924000
old=$bus/accelerometer@1e
accel=$bus/accelerometer@18
expect s "$bus" status okay
# Do not overwrite a different sensor or put two devices at one address.
sensor=
children=$(fdtget -l "$base" "$bus")
for child in $children; do
    reg=$(fdtget -tx -d none "$base" "$bus/$child" reg)
    case "$child:$reg" in
        accelerometer@1e:1e|accelerometer@18:18)
            [ -z "$sensor" ] || die "Ambiguous accelerometer nodes"
            sensor=$bus/$child ;;
        accelerometer@*|*@18:*|*:18|*:1e) die "Unexpected I2C device $child" ;;
    esac
done
[ -n "$sensor" ] || die "No supported accelerometer node"
status=$(fdtget -ts -d okay "$base" "$sensor" status)
[ "$status" = okay ] || die "Accelerometer disabled or unavailable"
if [ "$sensor" = "$old" ]; then
    case $(fdtget -ts "$base" "$old" compatible) in
        kionix,kx022-1020|kionix,kx023-1025|"kionix,kx022-1020 kionix,kx023-1025") ;;
        *) die "Unknown accelerometer at 0x1e" ;;
    esac
else
    expect s "$accel" compatible bosch,bma250e
    expect s "$accel" mount-matrix "-1 0 0 0 -1 0 0 0 1"
fi

# Phandle numbers can change between releases. Resolve the PM8226 rails
# from this tree and match them against the existing sensor's supplies.
rails=/remoteproc/smd-edge/rpm-requests/regulators
expect s "$rails" compatible qcom,rpm-pm8226-regulators
rail() {
    bytes=$(fdtget -tbx "$base" "$rails/$1" phandle)
    [ "$(printf '%s\n' "$bytes" | wc -w)" -eq 4 ] || die "Invalid $1 phandle size"
    id=$(fdtget -tx "$base" "$rails/$1" phandle)
    case "$id" in ''|0|ffffffff|*[!0-9a-f]*) die "Invalid $1 phandle" ;; esac
    printf '%s\n' "$id"
}
vdd=$(rail l15)
io=$(rail l6)
[ "$vdd" != "$io" ] || die "L15 and L6 must be distinct"
expect x "$sensor" vdd-supply "$vdd"
expect x "$sensor" vddio-supply "$io"

wifi=/soc/remoteproc@fb204000/smd-edge/wcnss/wifi
expect s "$wifi" compatible qcom,wcnss-wlan
expect s "$wifi" interrupt-names "tx rx"
case $(fdtget -tu "$base" "$wifi" interrupts) in
    "0 145 1 0 146 1"|"0 145 4 0 146 4") ;;
    *) die "Unexpected WLAN interrupts" ;;
esac

# The shared tree's SoC string cannot identify an LTE handset.
mss=/soc/remoteproc@fc880000
if [ "$lte" = yes ]; then
    s5=$(rail s5)
    [ "$s5" != "$io" ] && [ "$s5" != "$vdd" ] || die "Invalid S5 phandle"
    expect x "$mss" mss-supply "$s5"
    case $(fdtget -ts "$base" "$mss" compatible) in
        qcom,msm8226-mss-pil|qcom,msm8926-mss-pil) ;;
        *) die "Unknown modem binding" ;;
    esac
fi

# Accept the shared image or the web installer's Makepeace selection.
entry=$(awk -v xl="/xl/$name" -v root="/$name" '
    $1 == "label" { labels++ }
    $1 == "fdt" {
        fdt++
        if (NF != 2 || ($2 != "/qcom-msm8926-microsoft-superman-lte.dtb" &&
            $2 != xl && $2 != root)) bad = 1
        sub(/fdt[[:space:]].*/, "fdt " xl)
    }
    $1 == "append" {
        args++
        if (NF < 2) bad = 1
        for (i = 2; i <= NF; i++)
            if ($i ~ /^cheip[.]off=/ && ($i != "cheip.off=modem" || ++off > 1)) bad = 1
        if (!off) sub(/append[[:space:]]+/, "append cheip.off=modem ")
    }
    $1 == "kernel" { kernel++; if (NF != 2 || $2 != "/vmlinuz") bad = 1 }
    $1 == "initrd" { initrd++; if (NF != 2 || $2 != "/initramfs") bad = 1 }
    tolower($1) ~ /^(fdtdir|devicetree|devicetreedir|include|linux)$/ { bad = 1 }
    $1 != tolower($1) && tolower($1) ~ /^(label|fdt|kernel|initrd|append)$/ { bad = 1 }
    { print }
    END { exit (bad || labels != 1 || kernel != 1 || initrd != 1 || fdt != 1 || args != 1) }
' "$conf") || die "Unexpected extlinux configuration"

mkdir -- "$out"
mkdir "$out/xl" "$out/extlinux"
# Edit the binary directly. A DTS round trip with dtc 1.7.0 can corrupt
# cpu-release-addr on the parked cores by treating the cells as strings.
cat "$base" > "$dtb"
if [ "$sensor" = "$old" ]; then
    fdtput -r "$dtb" "$old"
    fdtput -c "$dtb" "$accel"
    fdtput -ts "$dtb" "$accel" compatible bosch,bma250e
    fdtput -tx "$dtb" "$accel" reg 18
    fdtput -tx "$dtb" "$accel" vdd-supply "$vdd"
    fdtput -tx "$dtb" "$accel" vddio-supply "$io"
    fdtput -ts -- "$dtb" "$accel" mount-matrix -1 0 0 0 -1 0 0 0 1
fi
fdtput -tu "$dtb" "$wifi" interrupts 0 145 4 0 146 4
if [ "$lte" = yes ]; then
    if fdtget -p "$dtb" "$mss" | grep -qx 'qcom,ext-bhs-reg'; then
        fdtput -d "$dtb" "$mss" qcom,ext-bhs-reg
    fi
    fdtput -ts "$dtb" "$mss" compatible qcom,msm8926-mss-pil
fi
for cpu in 1 2 3; do
    node=/cpus/cpu@$cpu
    addr=$(fdtget -tx "$dtb" "$node" cpu-release-addr)
    expect x "$node" cpu-release-addr "$addr"
done

# cheip-bootfix saves the root copy while the installer uses /xl/.
cp "$dtb" "$out/$name"
printf '%s\n' "$entry" > "$out/extlinux/extlinux.conf"
