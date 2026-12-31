#!/usr/bin/env bash
# Read-only elish device probe. Never writes to the device or changes its state.
# Usage: scripts/probe-elish-device.sh [--serial SERIAL] [--out DIR]
set -euo pipefail

SERIAL="${ANDROID_SERIAL:-}"
OUT=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --serial) SERIAL="${2:?}"; shift 2 ;;
        --out) OUT="${2:?}"; shift 2 ;;
        -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

ADB="${ADB:-adb}"
command -v "$ADB" >/dev/null || { echo "adb not found in PATH" >&2; exit 1; }
OUT="${OUT:-/tmp/opencode/elish-probe-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
adb_cmd() {
    if [ -n "$SERIAL" ]; then "$ADB" -s "$SERIAL" "$@"; else "$ADB" "$@"; fi
}
shell() { adb_cmd shell "$@"; }
# Read a device file read-only, preferring direct shell then su -c if direct fails.
dump_file() {
    local remote="$1" local="$2"
    if adb_cmd exec-out "cat '$remote'" > "$local" 2>/dev/null && [ -s "$local" ]; then
        return 0
    fi
    rm -f "$local"
    if adb_cmd exec-out su -c "cat '$remote'" > "$local" 2>/dev/null && [ -s "$local" ]; then
        return 0
    fi
    rm -f "$local"
    echo "WARN: cannot read $remote" >&2
    return 1
}
is_fdt() {
    [ -s "$1" ] && [ "$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n')" = "d00dfeed" ]
}
is_gpt() {
    [ -s "$1" ] && [ "$(head -c 8 "$1" 2>/dev/null)" = "EFI PART" ]
}

echo "== devices ==" | tee "$OUT/report.txt"
adb_cmd devices -l | tee -a "$OUT/report.txt"
STATE="$(adb_cmd get-state 2>/dev/null || true)"
[ "$STATE" = "device" ] || { echo "device is not in authorized ADB state: ${STATE:-none}" >&2; exit 1; }

shell 'getprop' > "$OUT/props.txt" 2>&1 || true
shell 'id' > "$OUT/id.txt" 2>&1 || true
shell 'cat /proc/cmdline' > "$OUT/cmdline.txt" 2>&1 || true
shell 'cat /proc/iomem' > "$OUT/iomem.txt" 2>&1 || true
shell 'cat /proc/meminfo' > "$OUT/meminfo.txt" 2>&1 || true
shell 'cat /proc/partitions' > "$OUT/partitions.txt" 2>&1 || true
shell 'ls -l /dev/block/by-name' > "$OUT/by-name.txt" 2>&1 || true
shell 'blockdev --getsize64 /dev/block/sda; blockdev --getss /dev/block/sda' > "$OUT/ufs-sda.txt" 2>&1 || true
shell 'dumpsys battery' > "$OUT/battery.txt" 2>&1 || true
if adb_cmd shell 'su -c id' > "$OUT/id-root.txt" 2>&1; then
    adb_cmd shell 'su -c "cat /proc/cmdline"' > "$OUT/cmdline.txt" 2>&1 || true
    adb_cmd shell 'su -c "cat /proc/iomem"' > "$OUT/iomem.txt" 2>&1 || true
    adb_cmd shell 'su -c "cat /proc/partitions"' > "$OUT/partitions.txt" 2>&1 || true
    adb_cmd shell 'su -c "ls -l /dev/block/by-name"' > "$OUT/by-name.txt" 2>&1 || true
    adb_cmd shell 'su -c "blockdev --getsize64 /dev/block/sda; blockdev --getss /dev/block/sda"' > "$OUT/ufs-sda.txt" 2>&1 || true
else
    rm -f "$OUT/id-root.txt"
fi

for prop in ro.product.device ro.product.model ro.build.fingerprint ro.boot.flash.locked ro.boot.vbmeta.device_state ro.boot.verifiedbootstate ro.boot.slot_suffix; do
    value="$(shell "getprop $prop" 2>/dev/null | tr -d '\r' || true)"
    printf '%s=%s\n' "$prop" "$value" | tee -a "$OUT/report.txt"
done

# Live FDT (the exact hardware DTB used by Android; needed to replace the placeholder hardware.dtb).
if dump_file /sys/firmware/fdt "$OUT/fdt.dtb" && is_fdt "$OUT/fdt.dtb"; then
    sha256sum "$OUT/fdt.dtb" | tee -a "$OUT/report.txt"
    ls -l "$OUT/fdt.dtb" | tee -a "$OUT/report.txt"
else
    rm -f "$OUT/fdt.dtb"
    echo "WARN: cannot read valid FDT (needs root or readable /sys/firmware/fdt)" | tee -a "$OUT/report.txt"
fi

# GPT primary and backup copies, read-only from the raw UFS device.
dump_dd() {
    local command="$1" local="$2"
    if adb_cmd exec-out "$command" > "$local" 2>/dev/null && is_gpt "$local"; then
        return 0
    fi
    rm -f "$local"
    if adb_cmd exec-out su -c "$command" > "$local" 2>/dev/null && is_gpt "$local"; then
        return 0
    fi
    rm -f "$local"
    return 1
}
if dump_dd "dd if=/dev/block/sda bs=4096 skip=1 count=5 2>/dev/null" "$OUT/gpt-primary.bin"; then
    sha256sum "$OUT/gpt-primary.bin" | tee -a "$OUT/report.txt"
else
    echo "WARN: cannot read GPT primary (needs root)" | tee -a "$OUT/report.txt"
fi
BYTES="$(grep -m1 -E '^[0-9]+$' "$OUT/ufs-sda.txt" 2>/dev/null || true)"
if [ -n "$BYTES" ] && [ "$BYTES" -gt 0 ] 2>/dev/null; then
    BACKUP_SKIP=$(( BYTES / 4096 - 5 ))
    if dump_dd "dd if=/dev/block/sda bs=4096 skip=$BACKUP_SKIP count=5 2>/dev/null" "$OUT/gpt-backup.bin"; then
        sha256sum "$OUT/gpt-backup.bin" | tee -a "$OUT/report.txt"
    else
        echo "WARN: cannot read GPT backup (needs root)" | tee -a "$OUT/report.txt"
    fi
else
    echo "WARN: unknown /dev/block/sda size; skipped GPT backup read" | tee -a "$OUT/report.txt"
fi

{
    echo "saved: $OUT"
    echo "root id: $(cat "$OUT/id.txt" 2>/dev/null | tr -d '\r')"
    echo "meminfo total: $(grep -m1 MemTotal "$OUT/meminfo.txt" 2>/dev/null || true)"
    echo "sda: $(tr '\n' ' ' < "$OUT/ufs-sda.txt" 2>/dev/null || true)"
    echo "FDT sha256: $(sha256sum "$OUT/fdt.dtb" 2>/dev/null | cut -d' ' -f1 || echo missing)"
} | tee -a "$OUT/report.txt"

if [ -f "$OUT/fdt.dtb" ] && command -v dtc >/dev/null; then
    echo "== FDT summary ==" | tee -a "$OUT/report.txt"
    dtc -I dtb -O dts -q -o "$OUT/fdt.dts" "$OUT/fdt.dtb" 2>/dev/null || true
    grep -nE 'model =|compatible = "xiaomi|timebase-frequency|memory@|device_type = "memory"' "$OUT/fdt.dts" 2>/dev/null | head -20 | tee -a "$OUT/report.txt" || true
    if command -v fdtget >/dev/null; then
        for node in /memory /memory@80000000; do
            if fdtget -t x "$OUT/fdt.dtb" "$node" reg >/dev/null 2>&1; then
                echo "memory node $node reg: $(fdtget -t x "$OUT/fdt.dtb" "$node" reg)" | tee -a "$OUT/report.txt"
            fi
        done
    fi
fi
