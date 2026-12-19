#!/bin/sh
# Deterministic backlight device picker and controller for Tacit.
# Avoids brightnessctl's alphabetical default (which picks dead firmware/platform stubs like
# acpi_video0 or ideapad ahead of intel_backlight / amdgpu_bl0 / nvidia_wmi_ec_backlight on
# hybrid Intel+NVIDIA laptops such as Lenovo Legion).
#
# Usage:
#   backlight-ctrl.sh list [screen_name]
#   backlight-ctrl.sh read [screen_name]
#   backlight-ctrl.sh set <brightnessctl_value> [screen_name]

set -eu

SYS_ROOT=${TACIT_BACKLIGHT_ROOT:-/sys/class/backlight}
BCTL=${TACIT_BRIGHTNESSCTL:-brightnessctl}

pick_devices() {
    screen_name=${1:-}
    [ -d "$SYS_ROOT" ] || return 0

    best_tier=99
    best_dev=""
    ec_dev=""

    for dir in "$SYS_ROOT"/*; do
        [ -d "$dir" ] || continue
        dev=${dir##*/}
        max_b=$(cat "$dir/max_brightness" 2>/dev/null || printf '')
        case "$max_b" in
            ''|*[!0-9]*) continue ;;
            0) continue ;;
        esac

        btype=$(cat "$dir/type" 2>/dev/null || printf '')
        drm_enabled=""
        drm_status=""
        if [ -r "$dir/device/enabled" ]; then
            drm_enabled=$(cat "$dir/device/enabled" 2>/dev/null || printf '')
        fi
        if [ -r "$dir/device/status" ]; then
            drm_status=$(cat "$dir/device/status" 2>/dev/null || printf '')
        fi

        # Track EC MUX companion backlight (e.g. Lenovo Legion / ASUS Advanced Optimus)
        case "$dev" in
            nvidia_wmi_ec_backlight|*-ec-backlight)
                [ -z "$ec_dev" ] && ec_dev=$dev
                ;;
        esac

        tier=60
        case "$btype" in
            raw)
                if [ -n "$drm_enabled" ] || [ -n "$drm_status" ]; then
                    if [ "$drm_enabled" = "enabled" ] || [ "$drm_status" = "connected" ]; then
                        tier=20
                        if [ -n "$screen_name" ]; then
                            conn_path=$(readlink -f "$dir/device" 2>/dev/null || printf '')
                            conn_base=${conn_path##*/}
                            case "$conn_base" in
                                *-"$screen_name") tier=10 ;;
                            esac
                        fi
                    else
                        # Disconnected/disabled DRM panel (e.g. unused dGPU node in hybrid mode)
                        tier=65
                    fi
                else
                    # Platform-backed raw panel backlight (e.g. ARM/eDP platform backlight)
                    tier=30
                fi
                ;;
            platform)
                case "$dev" in
                    nvidia_wmi_ec_backlight|*-ec-backlight) tier=40 ;;
                    *) tier=45 ;;
                esac
                ;;
            firmware)
                tier=55
                ;;
        esac

        if [ "$tier" -lt "$best_tier" ]; then
            best_tier=$tier
            best_dev=$dev
        fi
    done

    [ -n "$best_dev" ] || return 0
    printf '%s\n' "$best_dev"
    # On hybrid MUX laptops where both an active raw DRM backlight (e.g. intel_backlight)
    # and an EC MUX backlight (nvidia_wmi_ec_backlight) exist, keep the companion in sync
    # on writes so brightness works regardless of whether BIOS routes PWM to iGPU or EC.
    if [ -n "$ec_dev" ] && [ "$ec_dev" != "$best_dev" ] && [ "$best_tier" -le 30 ]; then
        printf '%s\n' "$ec_dev"
    fi
}

cmd=${1:-}
case "$cmd" in
    list)
        pick_devices "${2:-}"
        ;;
    read)
        dev=$(pick_devices "${2:-}" | head -n 1)
        [ -n "$dev" ] || exit 0
        cur=$("$BCTL" -d "$dev" g 2>/dev/null || cat "$SYS_ROOT/$dev/brightness" 2>/dev/null || printf '')
        max=$("$BCTL" -d "$dev" m 2>/dev/null || cat "$SYS_ROOT/$dev/max_brightness" 2>/dev/null || printf '')
        [ -n "$cur" ] && [ -n "$max" ] || exit 0
        printf 'a b c %s %s\n' "$cur" "$max"
        ;;
    set)
        val=${2:-}
        screen=${3:-}
        [ -n "$val" ] || exit 1
        devs=$(pick_devices "$screen")
        if [ -z "$devs" ]; then
            exec "$BCTL" --class backlight -n2 set "$val" --quiet
        fi
        status=0
        for dev in $devs; do
            "$BCTL" -d "$dev" -n2 set "$val" --quiet || status=$?
        done
        exit "$status"
        ;;
    *)
        printf 'usage: %s {list|read|set <val>} [screen]\n' "$0" >&2
        exit 2
        ;;
esac
