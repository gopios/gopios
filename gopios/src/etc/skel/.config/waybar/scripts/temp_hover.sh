#!/usr/bin/env bash

# Find CPU and optional extra hwmon directories across Intel, AMD, ACPI, and Dell systems
CPU_DIR=""
CPU_DRIVER=""
ACPI_DIR=""
DELL_SMM_DIR=""

for d in /sys/class/hwmon/hwmon*; do
    [ -f "$d/name" ] || continue
    name=$(cat "$d/name")
    case "$name" in
        coretemp|k10temp|zenpower)
            if [ -z "$CPU_DIR" ]; then
                CPU_DIR="$d"
                CPU_DRIVER="$name"
            fi
            ;;
        acpitz)
            if [ -z "$ACPI_DIR" ]; then
                ACPI_DIR="$d"
            fi
            ;;
        dell_smm)
            DELL_SMM_DIR="$d"
            ;;
    esac
done

if [ -z "$CPU_DIR" ] && [ -n "$ACPI_DIR" ]; then
    CPU_DIR="$ACPI_DIR"
    CPU_DRIVER="acpitz"
fi

read_raw() {
    local file="$1"
    if [ -r "$file" ]; then
        cat "$file" 2>/dev/null
    fi
}

format_c() {
    local raw="$1"
    if [[ "$raw" =~ ^-?[0-9]+$ ]]; then
        echo "$((raw / 1000))°C"
    fi
}

cpu_raw=""
if [ -n "$CPU_DIR" ]; then
    # Prefer Tctl/Package label if present, otherwise temp1_input
    for lbl in "$CPU_DIR"/temp*_label; do
        [ -f "$lbl" ] || continue
        label_val=$(cat "$lbl" 2>/dev/null)
        if [[ "$label_val" == "Package id 0" || "$label_val" == "Tctl" || "$label_val" == "Tdie" ]]; then
            cpu_raw=$(read_raw "${lbl%_label}_input")
            break
        fi
    done
    if [ -z "$cpu_raw" ]; then
        cpu_raw=$(read_raw "$CPU_DIR/temp1_input")
    fi
fi

# Fallback to /sys/class/thermal/thermal_zone* if no hwmon CPU sensor found
if [ -z "$cpu_raw" ]; then
    for tz in /sys/class/thermal/thermal_zone*; do
        [ -r "$tz/temp" ] || continue
        cpu_raw=$(read_raw "$tz/temp")
        if [[ "$cpu_raw" =~ ^[0-9]+$ ]] && [ "$cpu_raw" -gt 0 ]; then
            CPU_DRIVER=$(cat "$tz/type" 2>/dev/null || echo "thermal")
            break
        fi
        cpu_raw=""
    done
fi

# Hide module cleanly if no temperature sensors are available (e.g. inside a VM)
if [ -z "$cpu_raw" ]; then
    printf '{"text": ""}\n'
    exit 0
fi

cpu_temp=$(format_c "$cpu_raw")
temp_c=$((cpu_raw / 1000))

icon=""
if [ "$temp_c" -ge 80 ]; then
    icon=""
elif [ "$temp_c" -ge 60 ]; then
    icon=""
fi

tooltip="Hardware Temperatures (${CPU_DRIVER})\\n-------------------------\\nCPU: ${cpu_temp}"

if [ -n "$CPU_DIR" ]; then
    for inp in "$CPU_DIR"/temp*_input; do
        [ -r "$inp" ] || continue
        lbl_file="${inp%_input}_label"
        [ -r "$lbl_file" ] || continue
        lbl=$(cat "$lbl_file" 2>/dev/null)
        val=$(format_c "$(read_raw "$inp")")
        [ -n "$val" ] && tooltip+="\\n  • ${lbl}: ${val}"
    done
fi

if [ -n "$DELL_SMM_DIR" ]; then
    for inp in "$DELL_SMM_DIR"/temp*_input; do
        [ -r "$inp" ] || continue
        lbl_file="${inp%_input}_label"
        lbl=$( [ -r "$lbl_file" ] && cat "$lbl_file" 2>/dev/null || basename "${inp%_input}" )
        val=$(format_c "$(read_raw "$inp")")
        [ -n "$val" ] && tooltip+="\\n  • ${lbl}: ${val}"
    done
fi

printf '{"text": "%s %s", "tooltip": "%s"}\n' "$icon" "$cpu_temp" "$tooltip"
