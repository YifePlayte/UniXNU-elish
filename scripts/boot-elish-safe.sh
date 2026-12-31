#!/usr/bin/env bash
# Safe RAM-only boot wrapper for elish. Refuses flash/erase/lock; only runs `fastboot boot`.
# Usage: scripts/boot-elish-safe.sh IMAGE
# Optional: ANDROID_SERIAL / ELISH_SERIAL, FASTBOOT, ELISH_UNLOCKED_CONFIRMED=1
set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "usage: $0 <boot.img>" >&2
    exit 2
fi
IMAGE="$1"
[ -f "$IMAGE" ] || { echo "image not found: $IMAGE" >&2; exit 1; }
FASTBOOT="${FASTBOOT:-fastboot}"
ADB="${ADB:-adb}"
command -v "$FASTBOOT" >/dev/null || { echo "fastboot not found in PATH" >&2; exit 1; }
SERIAL="${ANDROID_SERIAL:-${ELISH_SERIAL:-}}"

fb() {
    if [ -n "$SERIAL" ]; then "$FASTBOOT" -s "$SERIAL" "$@"; else "$FASTBOOT" "$@"; fi
}

if [ -z "$SERIAL" ]; then
    mapfile -t DEVICES < <("$FASTBOOT" devices 2>/dev/null | awk 'NF {print $1}')
    if [ "${#DEVICES[@]}" -eq 0 ]; then
        echo "no fastboot device found; connect elish in bootloader fastboot first" >&2
        exit 1
    fi
    if [ "${#DEVICES[@]}" -gt 1 ]; then
        echo "multiple fastboot devices; set ANDROID_SERIAL" >&2
        exit 1
    fi
    SERIAL="${DEVICES[0]}"
fi

PRODUCT="$(fb getvar product 2>&1 | sed -n 's/^product: *//p' | tr -d '\r' | head -1 || true)"
if [ "$PRODUCT" != "elish" ]; then
    echo "refusing: fastboot product is '${PRODUCT:-unknown}', expected elish" >&2
    exit 1
fi

UNLOCKED=""
# 1) Android property, when the device is in Android.
if command -v "$ADB" >/dev/null && "$ADB" -s "$SERIAL" get-state >/dev/null 2>&1; then
    LOCKED_PROP="$("$ADB" -s "$SERIAL" shell getprop ro.boot.flash.locked 2>/dev/null | tr -d '\r' || true)"
    case "$LOCKED_PROP" in
        0) UNLOCKED=yes ;;
        1) echo "refusing: Android reports ro.boot.flash.locked=1 (bootloader locked)" >&2; exit 1 ;;
    esac
fi
# 2) fastboot getvar unlocked (not implemented on elish, but harmless if present).
if [ -z "$UNLOCKED" ]; then
    GV="$(fb getvar unlocked 2>&1 | tr -d '\r' || true)"
    case "$GV" in
        *"unlocked: yes"*) UNLOCKED=yes ;;
        *"unlocked: no"*) echo "refusing: fastboot reports unlocked: no" >&2; exit 1 ;;
    esac
fi
# 3) fastboot oem device-info if the bootloader implements it.
if [ -z "$UNLOCKED" ]; then
    DI="$(fb oem device-info 2>&1 | tr -d '\r' || true)"
    case "$DI" in
        *"Device unlocked: true"*) UNLOCKED=yes ;;
        *"Device unlocked: false"*) echo "refusing: bootloader reports Device unlocked: false" >&2; exit 1 ;;
    esac
fi
if [ -z "$UNLOCKED" ]; then
    if [ "${ELISH_UNLOCKED_CONFIRMED:-0}" = "1" ]; then
        echo "WARN: bootloader cannot report unlock state; proceeding because ELISH_UNLOCKED_CONFIRMED=1" >&2
        UNLOCKED=yes
    else
        echo "refusing: cannot confirm bootloader unlock state from fastboot." >&2
        echo "Verify in Android: adb shell getprop ro.boot.flash.locked  (must be 0)," >&2
        echo "then rerun with ELISH_UNLOCKED_CONFIRMED=1 if the bootloader lacks the query." >&2
        exit 1
    fi
fi

BOOT_IMAGE="$IMAGE"
case "$FASTBOOT" in
    *.exe|*.EXE) BOOT_IMAGE="$(wslpath -w "$IMAGE")" ;;
esac

echo "serial: $SERIAL"
echo "product: $PRODUCT"
echo "image: $IMAGE ($(stat -c '%s' "$IMAGE") bytes)"
echo "fastboot image path: $BOOT_IMAGE"
sha256sum "$IMAGE"
echo "NOTE: only 'fastboot boot' will be issued; no partition is written and no lock state is changed."
fb boot "$BOOT_IMAGE"
