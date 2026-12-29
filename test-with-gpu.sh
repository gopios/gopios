#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TMP_BASE="${GOPIOS_TMP_DIR:-$(cd "$SCRIPT_DIR/.." && pwd -P)/tmp}"
OUT_DIR="$TMP_BASE/out"

DEFAULT_GPU_VENDOR="1002"
DEFAULT_GPU_DEVICE="67ff"
DEFAULT_AUDIO_DEVICE="aae0"
DEFAULT_GPU_PCI="0000:01:00.0"

MODE="run"
TARGET="latest"
TARGET_SET=0
GPU_ONLY=0
GPU_PCI_OVERRIDE=""
ROM_FILE_OVERRIDE=""
DUMP_ROM_OUT=""
SKIP_VENDOR_RESET=0
SKIP_PACKAGES=0
PASS_ARGS=()

show_help() {
    cat << 'HELPEOF'
Usage:
  ./test-with-gpu.sh --status               Check host VFIO / RX 550 passthrough readiness
  ./test-with-gpu.sh --setup [setup opts]   Configure host for non-root RX 550 VFIO passthrough
  ./test-with-gpu.sh --dump-rom [out.rom]   Dump & validate RX 550 VBIOS ROM for reliable passthrough
  ./test-with-gpu.sh --revert               Remove host VFIO drop-in configs created by --setup
  ./test-with-gpu.sh [target] [run opts]    Launch GopiOS VM with RX 550 GPU passthrough

Targets (run mode):
  latest (default)       Most recently built ISO in ../tmp/out
  desktop | server | nvidia | <path/to/file.iso>

Run Options:
  --iso, -i              Boot from installer ISO (default via test.sh)
  --disk, -d             Boot from installed virtual disk
  --gpu-only             Use -vga none (for a physical monitor plugged into the RX 550)
  --pci <addr>           Override GPU PCI address (e.g. 01:00.0 or 0000:01:00.0)
  --romfile <path>       Pass explicit VBIOS ROM file to QEMU (auto-detected if dumped)
  -- <qemu args...>      Forward extra arguments directly to QEMU

Setup Options (with --setup):
  --pci <addr>           Target GPU PCI address (default: auto-detect RX 550 1002:67ff)
  --skip-vendor-reset    Skip building/installing vendor-reset-dkms-git
  --skip-packages        Skip installing QEMU/OVMF/DKMS packages via pacman

Examples:
  ./test-with-gpu.sh --setup
  ./test-with-gpu.sh --status
  ./test-with-gpu.sh --dump-rom
  ./test-with-gpu.sh desktop
  ./test-with-gpu.sh desktop --gpu-only
  ./test-with-gpu.sh desktop --disk
HELPEOF
}

normalize_pci_addr() {
    local addr="${1#0000:}"
    if [[ "$addr" =~ ^[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
        echo "0000:${addr,,}"
    elif [[ "$1" =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
        echo "${1,,}"
    else
        echo ""
    fi
}

detect_gpu_pci() {
    if [[ -n "$GPU_PCI_OVERRIDE" ]]; then
        local norm
        norm=$(normalize_pci_addr "$GPU_PCI_OVERRIDE")
        if [[ -z "$norm" ]]; then
            echo "❌ Error: Invalid PCI address '$GPU_PCI_OVERRIDE' (expected e.g. 01:00.0)" >&2
            exit 1
        fi
        echo "$norm"
        return 0
    fi

    local dev vendor device class
    for dev in /sys/bus/pci/devices/*; do
        [[ -d "$dev" ]] || continue
        read -r vendor < "$dev/vendor" 2>/dev/null || continue
        read -r device < "$dev/device" 2>/dev/null || continue
        if [[ "$vendor" == "0x${DEFAULT_GPU_VENDOR}" && "$device" == "0x${DEFAULT_GPU_DEVICE}" ]]; then
            basename "$dev"
            return 0
        fi
    done

    if [[ -d "/sys/bus/pci/devices/$DEFAULT_GPU_PCI" ]]; then
        read -r class < "/sys/bus/pci/devices/$DEFAULT_GPU_PCI/class" 2>/dev/null || true
        if [[ "$class" == 0x0300* || "$class" == 0x0302* ]]; then
            echo "$DEFAULT_GPU_PCI"
            return 0
        fi
    fi

    return 1
}

pci_driver() {
    local dev="$1"
    if [[ -L "/sys/bus/pci/devices/$dev/driver" ]]; then
        basename "$(readlink "/sys/bus/pci/devices/$dev/driver")"
    else
        echo "none"
    fi
}

pci_vendor_device() {
    local dev="$1" v d
    read -r v < "/sys/bus/pci/devices/$dev/vendor" 2>/dev/null || v="0x0000"
    read -r d < "/sys/bus/pci/devices/$dev/device" 2>/dev/null || d="0x0000"
    echo "${v#0x}:${d#0x}"
}

is_pci_bridge() {
    local dev="$1" class
    read -r class < "/sys/bus/pci/devices/$dev/class" 2>/dev/null || return 1
    [[ "$class" == 0x0604* ]]
}

# Collect target GPU + same-slot sibling functions (e.g. 01:00.0 + 01:00.1)
collect_target_devices() {
    local gpu_pci="$1"
    local slot="${gpu_pci%.*}"
    local dev
    for dev in /sys/bus/pci/devices/"${slot}".*; do
        [[ -d "$dev" ]] || continue
        basename "$dev"
    done
}

collect_vfio_ids_csv() {
    local gpu_pci="$1"
    local ids=() dev id
    if [[ -L "/sys/bus/pci/devices/$gpu_pci/iommu_group" ]]; then
        local grp
        grp=$(basename "$(readlink "/sys/bus/pci/devices/$gpu_pci/iommu_group")")
        for dev in "/sys/kernel/iommu_groups/$grp/devices/"*; do
            dev=$(basename "$dev")
            is_pci_bridge "$dev" && continue
            id=$(pci_vendor_device "$dev")
            ids+=("$id")
        done
    else
        while IFS= read -r dev; do
            id=$(pci_vendor_device "$dev")
            ids+=("$id")
        done < <(collect_target_devices "$gpu_pci")
    fi

    if [[ ${#ids[@]} -eq 0 ]]; then
        echo "${DEFAULT_GPU_VENDOR}:${DEFAULT_GPU_DEVICE},${DEFAULT_GPU_VENDOR}:${DEFAULT_AUDIO_DEVICE}"
    else
        (IFS=,; echo "${ids[*]}")
    fi
}

find_ovmf() {
    local path
    for path in \
        "/usr/share/edk2/x64/OVMF.4m.fd" \
        "/usr/share/ovmf/x64/OVMF.4m.fd" \
        "/usr/share/edk2-ovmf/x64/OVMF.fd" \
        "/usr/share/ovmf/x64/OVMF.fd" \
        "/usr/share/edk2/ovmf/OVMF.fd" \
        "/usr/share/qemu/OVMF.fd"; do
        if [[ -f "$path" ]]; then
            echo "$path"
            return 0
        fi
    done
    return 1
}

kernel_is_at_least() {
    local req_major="$1" req_minor="$2"
    local kver major minor
    kver="$(uname -r)"
    major="${kver%%.*}"
    minor="${kver#*.}"
    minor="${minor%%.*}"
    (( major > req_major || (major == req_major && minor >= req_minor) ))
}

get_target_user() {
    if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
        echo "$SUDO_USER"
    else
        id -un
    fi
}

# Run a command with sudo unless already root
as_root() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

default_rom_path() {
    local gpu_pci="$1"
    local vd vendor_hex device_hex
    vd=$(pci_vendor_device "$gpu_pci")
    vendor_hex="${vd%%:*}"
    device_hex="${vd##*:}"
    echo "$OUT_DIR/vm/vbios-${vendor_hex}-${device_hex}.rom"
}

is_valid_vbios_rom() {
    local rom_path="$1"
    [[ -f "$rom_path" && -r "$rom_path" ]] || return 1
    local sz sig
    sz=$(stat -c%s "$rom_path" 2>/dev/null || echo 0)
    (( sz >= 32768 )) || return 1
    sig=$(od -An -tx1 -N2 "$rom_path" 2>/dev/null | tr -d ' \n')
    [[ "$sig" == "55aa" ]]
}

vendor_reset_has_d3hot_bug() {
    local src
    for src in /usr/src/vendor-reset-*/src/amd/common.c; do
        [[ -f "$src" ]] || continue
        if grep -q 'PCI_D3hot' "$src"; then
            return 0
        fi
    done
    return 1
}

dump_vbios_rom() {
    local gpu_pci="$1"
    local out_path="$2"
    local target_user="$3"
    local quiet="${4:-0}"

    local rom_sysfs="/sys/bus/pci/devices/$gpu_pci/rom"
    if [[ ! -f "$rom_sysfs" ]]; then
        [[ $quiet -eq 0 ]] && echo "❌ Error: $rom_sysfs not found."
        return 1
    fi

    mkdir -p "$(dirname "$out_path")"
    local tmp_rom
    tmp_rom=$(mktemp /tmp/vbios-dump.XXXXXX.rom)

    # Ensure GPU is awake in D0 before reading its Expansion ROM BAR
    if [[ -f "/sys/bus/pci/devices/$gpu_pci/d3cold_allowed" ]]; then
        echo 0 | as_root tee "/sys/bus/pci/devices/$gpu_pci/d3cold_allowed" >/dev/null 2>&1 || true
    fi
    if [[ -f "/sys/bus/pci/devices/$gpu_pci/power/control" ]]; then
        echo on | as_root tee "/sys/bus/pci/devices/$gpu_pci/power/control" >/dev/null 2>&1 || true
    fi

    local dump_ok=1
    if echo 1 | as_root tee "$rom_sysfs" >/dev/null 2>&1; then
        as_root cp "$rom_sysfs" "$tmp_rom" 2>/dev/null || dump_ok=0
        echo 0 | as_root tee "$rom_sysfs" >/dev/null 2>&1 || true
    else
        dump_ok=0
    fi

    if [[ $dump_ok -eq 1 ]] && is_valid_vbios_rom "$tmp_rom"; then
        mv "$tmp_rom" "$out_path"
        chmod 644 "$out_path"
        if [[ $EUID -eq 0 && "$target_user" != "root" ]]; then
            chown "$target_user:$target_user" "$out_path" 2>/dev/null || true
        fi
        local sz
        sz=$(stat -c%s "$out_path")
        echo "✅ Dumped valid VBIOS ROM (header 0x55aa, ${sz} bytes): $out_path"
        return 0
    fi

    rm -f "$tmp_rom"
    if [[ $quiet -eq 0 ]]; then
        echo "❌ Could not read a valid VBIOS ROM (0x55aa header) from $gpu_pci right now."
        echo "   This happens when the RX 550 is currently in a D3hot/uninitialized state after a prior VM run."
        echo "   Fix:"
        echo "     1. Ensure './test-with-gpu.sh --setup --skip-packages' has been applied (enables disable_idle_d3=1 and patches vendor-reset)."
        echo "     2. Cold-reboot (power off & back on) the host so the RX 550 comes up fresh from BIOS POST."
        echo "     3. Immediately run './test-with-gpu.sh --dump-rom' BEFORE launching a VM."
        echo "   (Or pass a verified ROM file directly with '--romfile /path/to/rx550.rom'.)"
    fi
    return 1
}

run_dump_rom() {
    local target_user gpu_pci out_path
    target_user=$(get_target_user)
    gpu_pci=$(detect_gpu_pci || true)
    if [[ -z "$gpu_pci" ]]; then
        echo "❌ Error: Could not detect RX 550 GPU. Specify with --pci <addr>."
        exit 1
    fi
    out_path="${DUMP_ROM_OUT:-$(default_rom_path "$gpu_pci")}"
    echo "💾 Dumping VBIOS ROM from $gpu_pci -> $out_path"
    as_root true
    dump_vbios_rom "$gpu_pci" "$out_path" "$target_user" 0
}

# ==============================================================================
# STATUS / DIAGNOSTICS
# ==============================================================================
run_status() {
    local gpu_pci=""
    gpu_pci=$(detect_gpu_pci || true)
    local target_user
    target_user=$(get_target_user)
    local issues=0
    local reboot_needed=0
    local relogin_needed=0

    echo "============================================================"
    echo "🎮 RX 550 GPU Passthrough Host Readiness Check"
    echo "============================================================"

    # 1. Target GPU
    if [[ -n "$gpu_pci" && -d "/sys/bus/pci/devices/$gpu_pci" ]]; then
        local ids_csv
        ids_csv=$(collect_vfio_ids_csv "$gpu_pci")
        echo "✅ Target GPU:       $gpu_pci (VFIO IDs: $ids_csv)"
    else
        echo "❌ Target GPU:       RX 550 (1002:67ff) not found"
        issues=$((issues + 1))
    fi

    # 2. BIOS VT-d / ACPI DMAR
    if [[ -e /sys/firmware/acpi/tables/DMAR ]] || [[ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ]]; then
        echo "✅ BIOS VT-d (DMAR): Enabled"
    else
        echo "❌ BIOS VT-d (DMAR): Disabled (enable VT-d in BIOS -> Settings -> IO Ports -> VT-d)"
        issues=$((issues + 1))
        reboot_needed=1
    fi

    # 3. Kernel cmdline
    local cmdline
    cmdline=$(< /proc/cmdline)
    if [[ "$cmdline" == *"intel_iommu=on"* ]]; then
        echo "✅ Kernel cmdline:   intel_iommu=on present"
    else
        echo "❌ Kernel cmdline:   intel_iommu=on missing"
        issues=$((issues + 1))
        reboot_needed=1
    fi

    # 4. IOMMU group & vfio-pci driver binding
    local iommu_group=""
    if [[ -n "$gpu_pci" && -L "/sys/bus/pci/devices/$gpu_pci/iommu_group" ]]; then
        iommu_group=$(basename "$(readlink "/sys/bus/pci/devices/$gpu_pci/iommu_group")")
        echo "✅ IOMMU Group:      Group $iommu_group"
        local dev drv all_vfio=1
        for dev in "/sys/kernel/iommu_groups/$iommu_group/devices/"*; do
            dev=$(basename "$dev")
            is_pci_bridge "$dev" && continue
            drv=$(pci_driver "$dev")
            if [[ "$drv" == "vfio-pci" ]]; then
                echo "   ✅ $dev ($(pci_vendor_device "$dev")) -> vfio-pci"
            else
                echo "   ❌ $dev ($(pci_vendor_device "$dev")) -> $drv (expected vfio-pci)"
                all_vfio=0
            fi
        done
        if [[ $all_vfio -eq 0 ]]; then
            issues=$((issues + 1))
            reboot_needed=1
            # Detect mkinitcpio preset ALL_config ignoring /etc/mkinitcpio.conf.d/
            if [[ -f /etc/mkinitcpio.conf ]] && ! grep -qE '^[[:space:]]*MODULES=.*vfio[_-]pci' /etc/mkinitcpio.conf; then
                if grep -qE '^ALL_config=' /etc/mkinitcpio.d/*.preset 2>/dev/null; then
                    echo "   ⚠️  Cause: vfio_pci is missing from /etc/mkinitcpio.conf MODULES (presets with ALL_config ignore /etc/mkinitcpio.conf.d/)."
                    echo "      Fix: run './test-with-gpu.sh --setup --skip-packages --skip-vendor-reset' and reboot."
                fi
            fi
        fi
    else
        echo "❌ IOMMU Group:      Not active (/sys/kernel/iommu_groups is empty)"
        if [[ -n "$gpu_pci" ]]; then
            local dev
            while IFS= read -r dev; do
                echo "   ℹ️  $dev ($(pci_vendor_device "$dev")) -> $(pci_driver "$dev")"
            done < <(collect_target_devices "$gpu_pci")
        fi
        issues=$((issues + 1))
        reboot_needed=1
    fi

    # 5. Non-root VFIO access (udev + kvm group + memlock)
    if [[ -n "$iommu_group" ]]; then
        local vfio_dev="/dev/vfio/$iommu_group"
        if [[ -r "$vfio_dev" && -w "$vfio_dev" ]]; then
            echo "✅ VFIO Device:      $vfio_dev is readable/writable"
        else
            echo "❌ VFIO Device:      $vfio_dev is not writable by $target_user"
            issues=$((issues + 1))
        fi
    else
        if [[ -f /etc/udev/rules.d/10-vfio.rules ]]; then
            echo "✅ VFIO udev rule:   /etc/udev/rules.d/10-vfio.rules installed"
        else
            echo "❌ VFIO udev rule:   /etc/udev/rules.d/10-vfio.rules missing"
            issues=$((issues + 1))
        fi
    fi

    if id -nG "$target_user" 2>/dev/null | grep -qw kvm; then
        if id -nG | grep -qw kvm; then
            echo "✅ Group 'kvm':      $target_user is active in kvm group"
        else
            echo "⚠️  Group 'kvm':      $target_user added to kvm, but current session needs re-login/reboot"
            relogin_needed=1
        fi
    else
        echo "❌ Group 'kvm':      $target_user is NOT in kvm group"
        issues=$((issues + 1))
        relogin_needed=1
    fi

    local memlock_kb
    memlock_kb=$(ulimit -l 2>/dev/null || echo "0")
    if [[ "$memlock_kb" == "unlimited" ]] || { [[ "$memlock_kb" =~ ^[0-9]+$ ]] && (( memlock_kb >= 4194304 )); }; then
        echo "✅ Memlock limit:    $memlock_kb (sufficient for VFIO DMA)"
    else
        echo "❌ Memlock limit:    ${memlock_kb} KB (too low for >=4GB VM RAM; need limits.d + systemd user.conf.d)"
        issues=$((issues + 1))
        relogin_needed=1
    fi

    # 6. vfio-pci idle D3 & Polaris power state
    if [[ -f /sys/module/vfio_pci/parameters/disable_idle_d3 ]]; then
        local d3_val
        d3_val=$(< /sys/module/vfio_pci/parameters/disable_idle_d3)
        if [[ "$d3_val" == "Y" || "$d3_val" == "1" ]]; then
            echo "✅ vfio-pci D3 fix:  disable_idle_d3=1 active (prevents Polaris D3hot ROM lockup)"
        else
            echo "❌ vfio-pci D3 fix:  disable_idle_d3=N (Polaris RX 550 can hang in D3hot with invalid 0x0000 ROM)"
            echo "   Fix: run './test-with-gpu.sh --setup --skip-packages' and reboot."
            issues=$((issues + 1))
            reboot_needed=1
        fi
    fi

    if [[ -n "$gpu_pci" && -f "/sys/bus/pci/devices/$gpu_pci/power_state" ]]; then
        local pstate
        pstate=$(< "/sys/bus/pci/devices/$gpu_pci/power_state")
        if [[ "$pstate" == "D0" ]]; then
            echo "✅ GPU power_state:  $pstate"
        else
            echo "⚠️  GPU power_state:  $pstate (expected D0; Polaris can lose VBIOS ROM in D3hot/D3cold)"
        fi
    fi

    # 7. vendor-reset (Polaris reset bug mitigation + Linux 6.x D3hot patch)
    if grep -q '^vendor_reset ' /proc/modules 2>/dev/null; then
        if vendor_reset_has_d3hot_bug; then
            echo "⚠️  vendor-reset:     Loaded, but /usr/src/vendor-reset-*/src/amd/common.c still puts GPU into PCI_D3hot after reset"
            echo "   Fix: run './test-with-gpu.sh --setup --skip-packages' to patch & rebuild DKMS, then cold-reboot."
            issues=$((issues + 1))
            reboot_needed=1
        else
            echo "✅ vendor-reset:     Kernel module loaded (PCI_D0 post-reset patch applied)"
        fi
    elif modinfo vendor-reset &>/dev/null; then
        echo "⚠️  vendor-reset:     Installed but not loaded yet (run: sudo modprobe vendor-reset)"
    else
        echo "⚠️  vendor-reset:     Not installed (recommended for RX 550 VM restarts without host reboot)"
    fi

    if [[ -n "$gpu_pci" && -f "/sys/bus/pci/devices/$gpu_pci/reset_method" ]]; then
        local rmethod
        rmethod=$(< "/sys/bus/pci/devices/$gpu_pci/reset_method")
        if [[ "$rmethod" == *"device_specific"* ]]; then
            echo "✅ GPU reset_method: $rmethod"
        else
            echo "ℹ️  GPU reset_method: $rmethod"
        fi
    fi

    # 8. Cached VBIOS ROM file (optional fallback against Polaris ROM read failures)
    if [[ -n "$gpu_pci" ]]; then
        local def_rom
        def_rom=$(default_rom_path "$gpu_pci")
        if is_valid_vbios_rom "$def_rom"; then
            echo "✅ VBIOS ROM cache:  $def_rom ($(stat -c%s "$def_rom") bytes, 0x55aa OK)"
        else
            echo "ℹ️  VBIOS ROM cache:  Not dumped yet (recommended after fresh cold boot: ./test-with-gpu.sh --dump-rom)"
        fi
    fi

    # 7. QEMU + GTK UI + OVMF
    if command -v qemu-system-x86_64 &>/dev/null; then
        echo "✅ QEMU:             $(qemu-system-x86_64 --version | head -1)"
    else
        echo "❌ QEMU:             qemu-system-x86_64 not installed (pacman -S qemu-desktop edk2-ovmf)"
        issues=$((issues + 1))
    fi

    local ovmf_path=""
    ovmf_path=$(find_ovmf || true)
    if [[ -n "$ovmf_path" ]]; then
        echo "✅ UEFI (OVMF):      $ovmf_path"
    else
        echo "❌ UEFI (OVMF):      Not found (pacman -S edk2-ovmf)"
        issues=$((issues + 1))
    fi

    # 8. Check VirtualBox module warning
    if grep -q '^vboxdrv ' /proc/modules 2>/dev/null; then
        echo "ℹ️  VirtualBox:       vboxdrv loaded (don't run VirtualBox VMs at the same time as KVM)"
    fi

    echo "============================================================"
    if [[ $issues -eq 0 && $relogin_needed -eq 0 ]]; then
        echo "🎉 Host is READY for non-root RX 550 GPU passthrough!"
        echo "   Run: ./test-with-gpu.sh desktop"
        return 0
    fi

    if [[ $reboot_needed -eq 1 ]]; then
        echo "🔄 Host REBOOT required (and BIOS VT-d must be enabled)."
    elif [[ $relogin_needed -eq 1 ]]; then
        echo "🔄 Re-login or reboot required for kvm group & memlock limit changes."
    fi
    echo "💡 Run './test-with-gpu.sh --setup' to configure missing host items."
    return 1
}

# ==============================================================================
# BOOTLOADER CONFIGURATION HELPER
# ==============================================================================
append_params_to_string() {
    local current="$1"
    shift
    local param result="$current"
    for param in "$@"; do
        local key="${param%%=*}"
        if [[ "$param" == *"="* ]]; then
            # Replace existing key=value or append
            if [[ " $result " == *" ${key}="* ]]; then
                local esc_key="${key//./\\.}"
                result=$(printf '%s\n' "$result" | sed -E "s#(^|[[:space:]])${esc_key}=[^[:space:]]*#\1${param}#g")
            else
                result="${result:+${result} }${param}"
            fi
        else
            if [[ " $result " != *" ${param} "* ]]; then
                result="${result:+${result} }${param}"
            fi
        fi
    done
    echo "$result"
}

configure_bootloader() {
    local ids_csv="$1"
    local params=("intel_iommu=on" "iommu=pt" "vfio-pci.ids=${ids_csv}" "vfio-pci.disable_idle_d3=1")
    local updated=0

    # 1. systemd-boot entries (/boot/loader/entries or /efi/loader/entries)
    # Note: ESP mounts often use fmask=0077,dmask=0077 (root-only), so probe/read via as_root.
    local entries_dir=""
    local entry_files=()
    local candidate_dirs=(/boot/loader/entries /efi/loader/entries /boot/efi/loader/entries)
    if command -v bootctl &>/dev/null; then
        local esp_path=""
        esp_path=$(as_root bootctl -p 2>/dev/null || true)
        if [[ -n "$esp_path" ]]; then
            candidate_dirs+=("${esp_path}/loader/entries")
        fi
    fi

    local d
    for d in "${candidate_dirs[@]}"; do
        if as_root test -d "$d"; then
            mapfile -t entry_files < <(as_root find "$d" -maxdepth 1 -type f -name '*.conf' 2>/dev/null | sort)
            if [[ ${#entry_files[@]} -gt 0 ]]; then
                entries_dir="$d"
                break
            fi
        fi
    done

    if [[ -n "$entries_dir" ]]; then
        echo "🔧 Detected systemd-boot entries in $entries_dir"
        local entry
        for entry in "${entry_files[@]}"; do
            # Skip fallback/windows/non-linux entries without an options line
            as_root grep -qE '^options[[:space:]]' "$entry" || continue
            as_root cp -n "$entry" "${entry}.vfio.bak" 2>/dev/null || true
            local cur_opts new_opts
            cur_opts=$(as_root grep -E '^options[[:space:]]' "$entry" | head -1 | sed -E 's/^options[[:space:]]+//')
            new_opts=$(append_params_to_string "$cur_opts" "${params[@]}")
            if [[ "$cur_opts" != "$new_opts" ]]; then
                as_root env NEW_OPTS="options $new_opts" awk '
                    !done && /^options[[:space:]]/ { print ENVIRON["NEW_OPTS"]; done=1; next }
                    { print }
                ' "$entry" | as_root tee "${entry}.tmp" >/dev/null
                as_root mv "${entry}.tmp" "$entry"
                echo "   ✅ Updated $entry"
            else
                echo "   ✅ Already configured: $entry"
            fi
            updated=1
        done

        # Also update /etc/sdboot-manage.conf if present (CachyOS sdboot-manage)
        if [[ -f /etc/sdboot-manage.conf ]]; then
            as_root cp -n /etc/sdboot-manage.conf /etc/sdboot-manage.conf.vfio.bak 2>/dev/null || true
            local cur_sd new_sd
            cur_sd=$(grep -E '^LINUX_OPTIONS=' /etc/sdboot-manage.conf | head -1 | sed -E 's/^LINUX_OPTIONS="?(.*)"?$/\1/' | sed 's/"$//')
            new_sd=$(append_params_to_string "$cur_sd" "${params[@]}")
            if grep -qE '^LINUX_OPTIONS=' /etc/sdboot-manage.conf; then
                as_root sed -i -E "s|^LINUX_OPTIONS=.*|LINUX_OPTIONS=\"${new_sd}\"|" /etc/sdboot-manage.conf
            else
                echo "LINUX_OPTIONS=\"${new_sd}\"" | as_root tee -a /etc/sdboot-manage.conf >/dev/null
            fi
            echo "   ✅ Updated /etc/sdboot-manage.conf"
        fi
    fi

    # 2. Limine (/etc/default/limine or /boot/limine.conf)
    if [[ $updated -eq 0 && -f /etc/default/limine ]]; then
        echo "🔧 Detected Limine (/etc/default/limine)"
        as_root cp -n /etc/default/limine /etc/default/limine.vfio.bak 2>/dev/null || true
        if ! grep -q "vfio-pci.disable_idle_d3=1" /etc/default/limine; then
            if grep -q "intel_iommu=on" /etc/default/limine; then
                echo 'KERNEL_CMDLINE[default]+=" vfio-pci.disable_idle_d3=1"' | as_root tee -a /etc/default/limine >/dev/null
            else
                echo "KERNEL_CMDLINE[default]+=\" intel_iommu=on iommu=pt vfio-pci.ids=${ids_csv} vfio-pci.disable_idle_d3=1\"" | as_root tee -a /etc/default/limine >/dev/null
            fi
            echo "   ✅ Appended VFIO kernel params to /etc/default/limine"
            if command -v limine-mkinitcpio &>/dev/null; then
                as_root limine-mkinitcpio
            elif command -v limine-update &>/dev/null; then
                as_root limine-update
            fi
        else
            echo "   ✅ Already configured: /etc/default/limine"
        fi
        updated=1
    fi

    # 3. GRUB (/etc/default/grub)
    if [[ $updated -eq 0 && -f /etc/default/grub ]] && command -v grub-mkconfig &>/dev/null; then
        echo "🔧 Detected GRUB (/etc/default/grub)"
        as_root cp -n /etc/default/grub /etc/default/grub.vfio.bak 2>/dev/null || true
        local cur_grub new_grub
        cur_grub=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub | head -1 | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/')
        new_grub=$(append_params_to_string "$cur_grub" "${params[@]}")
        if [[ "$cur_grub" != "$new_grub" ]]; then
            as_root sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${new_grub}\"|" /etc/default/grub
            echo "   ✅ Updated /etc/default/grub"
            if as_root test -f /boot/grub/grub.cfg; then
                as_root grub-mkconfig -o /boot/grub/grub.cfg
            fi
        else
            echo "   ✅ Already configured: /etc/default/grub"
        fi
        updated=1
    fi

    if [[ $updated -eq 0 ]]; then
        echo "⚠️  Could not auto-detect an active bootloader config under /boot or /efi."
        echo "   Please manually add these kernel parameters to your bootloader entry:"
        echo "     intel_iommu=on iommu=pt vfio-pci.ids=${ids_csv} vfio-pci.disable_idle_d3=1"
    fi
}

# ==============================================================================
# VENDOR-RESET DKMS INSTALLER (with Linux 6.12+ & PCI_D0 post-reset patches)
# ==============================================================================
patch_installed_vendor_reset_d3hot() {
    local common_c patched=0
    for common_c in /usr/src/vendor-reset-*/src/amd/common.c; do
        [[ -f "$common_c" ]] || continue
        if grep -q 'PCI_D3hot' "$common_c"; then
            local src_dir pkg_ver
            src_dir=$(dirname "$(dirname "$(dirname "$common_c")")")
            pkg_ver=$(basename "$src_dir")
            pkg_ver="${pkg_ver#vendor-reset-}"
            echo "🔧 Patching $common_c: keep GPU/audio in PCI_D0 after reset (fixes Polaris invalid 0x0000 ROM on Linux 6.x)..."
            as_root cp -n "$common_c" "${common_c}.vfio.bak" 2>/dev/null || true
            as_root sed -i 's/pci_set_power_state(\([^,]*\),[[:space:]]*PCI_D3hot)/pci_set_power_state(\1, PCI_D0)/g' "$common_c"
            patched=1
            if command -v dkms &>/dev/null && [[ -n "$pkg_ver" ]]; then
                echo "🔄 Rebuilding vendor-reset/$pkg_ver DKMS module for $(uname -r)..."
                as_root dkms remove "vendor-reset/${pkg_ver}" -k "$(uname -r)" 2>/dev/null || true
                as_root dkms build "vendor-reset/${pkg_ver}" -k "$(uname -r)" --force
                as_root dkms install "vendor-reset/${pkg_ver}" -k "$(uname -r)" --force
                as_root depmod -a
                echo "✅ Rebuilt and installed patched vendor-reset/$pkg_ver."
            fi
        fi
    done
    if [[ $patched -eq 0 ]]; then
        echo "✅ vendor-reset PCI_D0 post-reset patch already applied."
    fi
}

install_vendor_reset() {
    local target_user="$1"
    local gpu_pci="$2"
    local gpu_vd vendor_hex device_hex
    gpu_vd=$(pci_vendor_device "$gpu_pci")
    vendor_hex="${gpu_vd%%:*}"
    device_hex="${gpu_vd##*:}"

    if modinfo vendor-reset &>/dev/null; then
        echo "✅ vendor-reset kernel module is already installed."
        patch_installed_vendor_reset_d3hot
    else
        echo "📦 Building and installing vendor-reset-dkms-git from AUR..."
        if [[ $EUID -eq 0 && "$target_user" == "root" ]]; then
            echo "⚠️  Skipping AUR build: makepkg cannot run as root. Run --setup as your normal user (it calls sudo internally)."
        else
            local build_dir
            build_dir=$(mktemp -d /tmp/vendor-reset-build.XXXXXX)
            if [[ $EUID -eq 0 ]]; then
                chown "$target_user:$target_user" "$build_dir"
            fi

            local build_ok=1
            local build_script="$build_dir/build.sh"
            cat << 'BUILDEOF' > "$build_script"
#!/bin/bash
set -euo pipefail
cd "$1"
git clone --depth 1 https://aur.archlinux.org/vendor-reset-dkms-git.git repo
cd repo

# Apply compatibility patches:
# 1. Linux 6.12+ moved <asm/unaligned.h> to <linux/unaligned.h> in src/amd/amdgpu/atom.c
# 2. Keep GPU & audio in PCI_D0 in amd_common_post_reset() so Linux 6.x vfio-pci does not
#    read an all-zero VBIOS ROM (0x0000) from a D3hot Polaris GPU before guest boot.
cat << PATCHEOF >> PKGBUILD

prepare() {
    cd "\$srcdir/vendor-reset"
    if [[ "${2:-0}" == "1" && -f src/amd/amdgpu/atom.c ]]; then
        sed -i 's|<asm/unaligned\.h>|<linux/unaligned.h>|g' src/amd/amdgpu/atom.c
    fi
    if [[ -f src/amd/common.c ]]; then
        sed -i 's|pci_set_power_state(\([^,]*\),[[:space:]]*PCI_D3hot)|pci_set_power_state(\1, PCI_D0)|g' src/amd/common.c
    fi
}
PATCHEOF

makepkg -si --noconfirm
BUILDEOF
            chmod +x "$build_script"
            local need_612_patch=0
            if kernel_is_at_least 6 12; then
                need_612_patch=1
            fi

            if [[ $EUID -eq 0 ]]; then
                su - "$target_user" -c "bash '$build_script' '$build_dir' '$need_612_patch'" || build_ok=0
            else
                bash "$build_script" "$build_dir" "$need_612_patch" || build_ok=0
            fi

            rm -rf "$build_dir"
            if [[ $build_ok -eq 0 ]]; then
                echo "⚠️  Warning: vendor-reset-dkms-git build failed (check network/headers). Continuing remaining VFIO setup."
            else
                echo "✅ vendor-reset-dkms-git installed."
            fi
        fi
    fi

    # Configure auto-load + udev reset_method=device_specific + keep GPU/audio awake in D0
    if modinfo vendor-reset &>/dev/null; then
        echo "vendor-reset" | as_root tee /etc/modules-load.d/vendor-reset.conf >/dev/null
        {
            echo "# Managed by test-with-gpu.sh — enable vendor-reset device_specific reset & prevent D3cold/D3hot on AMD RX 550"
            echo "ACTION==\"add\", SUBSYSTEM==\"pci\", ATTR{vendor}==\"0x${vendor_hex}\", ATTR{device}==\"0x${device_hex}\", RUN+=\"/bin/sh -c '/usr/bin/modprobe vendor-reset && echo device_specific > /sys\$devpath/reset_method; echo 0 > /sys\$devpath/d3cold_allowed 2>/dev/null || true; echo on > /sys\$devpath/power/control 2>/dev/null || true'\""
            local sib sib_vd sib_v sib_d
            while IFS= read -r sib; do
                [[ "$sib" == "$gpu_pci" ]] && continue
                sib_vd=$(pci_vendor_device "$sib")
                sib_v="${sib_vd%%:*}"
                sib_d="${sib_vd##*:}"
                echo "ACTION==\"add\", SUBSYSTEM==\"pci\", ATTR{vendor}==\"0x${sib_v}\", ATTR{device}==\"0x${sib_d}\", RUN+=\"/bin/sh -c 'echo 0 > /sys\$devpath/d3cold_allowed 2>/dev/null || true; echo on > /sys\$devpath/power/control 2>/dev/null || true'\""
            done < <(collect_target_devices "$gpu_pci")
        } | as_root tee /etc/udev/rules.d/99-vendor-reset.rules >/dev/null

        as_root modprobe vendor-reset 2>/dev/null || true
        if [[ -w "/sys/bus/pci/devices/$gpu_pci/reset_method" ]] || as_root test -f "/sys/bus/pci/devices/$gpu_pci/reset_method"; then
            echo device_specific | as_root tee "/sys/bus/pci/devices/$gpu_pci/reset_method" >/dev/null 2>&1 || true
        fi
        local dev
        while IFS= read -r dev; do
            echo 0 | as_root tee "/sys/bus/pci/devices/$dev/d3cold_allowed" >/dev/null 2>&1 || true
            echo on | as_root tee "/sys/bus/pci/devices/$dev/power/control" >/dev/null 2>&1 || true
        done < <(collect_target_devices "$gpu_pci")
        echo "✅ Configured /etc/modules-load.d/vendor-reset.conf and /etc/udev/rules.d/99-vendor-reset.rules"
    fi
}

# ==============================================================================
# MKINITCPIO EARLY VFIO MODULE CONFIGURATION
# ==============================================================================
# Note: Arch/CachyOS presets in /etc/mkinitcpio.d/*.preset commonly set
# ALL_config="/etc/mkinitcpio.conf", which passes `-c /etc/mkinitcpio.conf`
# to mkinitcpio and disables /etc/mkinitcpio.conf.d/ drop-ins (_optconfd=0).
# Therefore we update /etc/mkinitcpio.conf directly so vfio_pci is guaranteed
# to be packed into the initramfs and load before the kms hook loads amdgpu.
configure_mkinitcpio_vfio() {
    local conf="/etc/mkinitcpio.conf"
    if [[ ! -f "$conf" ]]; then
        echo "❌ Error: $conf not found."
        exit 1
    fi

    as_root cp -n "$conf" "${conf}.vfio.bak" 2>/dev/null || true

    # Remove legacy drop-in if present so there is a single source of truth
    if [[ -f /etc/mkinitcpio.conf.d/vfio.conf ]]; then
        as_root rm -f /etc/mkinitcpio.conf.d/vfio.conf
    fi

    local tmp_conf
    tmp_conf=$(mktemp /tmp/mkinitcpio.conf.XXXXXX)

    if grep -qE '^[[:space:]]*MODULES=\([^)]*\)[[:space:]]*(#.*)?$' "$conf"; then
        # Single-line MODULES=(...) — prepend vfio modules idempotently
        awk '
            !done && /^[[:space:]]*MODULES=\([^)]*\)[[:space:]]*(#.*)?$/ {
                line = $0
                sub(/^[[:space:]]*MODULES=\(/, "", line)
                sub(/\)[[:space:]]*(#.*)?$/, "", line)
                n = split(line, mods, /[[:space:]]+/)
                out = "vfio_pci vfio vfio_iommu_type1"
                for (i = 1; i <= n; i++) {
                    m = mods[i]
                    if (m == "" || m == "vfio_pci" || m == "vfio-pci" || m == "vfio" || m == "vfio_iommu_type1" || m == "vfio-iommu-type1") {
                        continue
                    }
                    out = out " " m
                }
                print "MODULES=(" out ")"
                done = 1
                next
            }
            { print }
        ' "$conf" > "$tmp_conf"
    else
        # Multi-line or missing MODULES — append a clearly marked managed block
        awk '
            /^# >>> test-with-gpu\.sh VFIO >>>$/ { skip = 1; next }
            /^# <<< test-with-gpu\.sh VFIO <<<$/ { skip = 0; next }
            !skip { print }
        ' "$conf" > "$tmp_conf"
        cat << 'EOF' >> "$tmp_conf"

# >>> test-with-gpu.sh VFIO >>>
MODULES=(vfio_pci vfio vfio_iommu_type1 "${MODULES[@]}")
# <<< test-with-gpu.sh VFIO <<<
EOF
    fi

    as_root cp "$tmp_conf" "$conf"
    rm -f "$tmp_conf"
    echo "✅ Updated $conf ($(grep -E '^[[:space:]]*MODULES=' "$conf" | tail -1))"

    echo "🔄 Rebuilding initramfs (mkinitcpio -P)..."
    as_root mkinitcpio -P
    echo "✅ Initramfs rebuilt."

    # Verify vfio-pci is actually present in generated initramfs image(s)
    if command -v lsinitcpio &>/dev/null; then
        local preset img checked=0
        for preset in /etc/mkinitcpio.d/*.preset; do
            [[ -f "$preset" ]] || continue
            while IFS= read -r img; do
                img="${img#\"}"
                img="${img%\"}"
                img="${img#\'}"
                img="${img%\'}"
                [[ -n "$img" ]] || continue
                if as_root test -f "$img"; then
                    checked=1
                    if as_root lsinitcpio "$img" 2>/dev/null | grep -E 'vfio[-_]pci\.ko' >/dev/null; then
                        echo "✅ Verified vfio-pci is packed inside $img"
                    else
                        echo "❌ Warning: vfio-pci was NOT found inside $img! Check $conf and $preset."
                    fi
                fi
            done < <(grep -E '^[[:space:]]*default_image=' "$preset" | sed -E 's/^[[:space:]]*default_image=//')
        done
        if [[ $checked -eq 0 ]]; then
            echo "ℹ️  Could not locate initramfs image path to verify with lsinitcpio."
        fi
    fi
}

revert_mkinitcpio_vfio() {
    local conf="/etc/mkinitcpio.conf"
    [[ -f "$conf" ]] || return 0

    local tmp_conf
    tmp_conf=$(mktemp /tmp/mkinitcpio.conf.XXXXXX)

    awk '
        /^# >>> test-with-gpu\.sh VFIO >>>$/ { skip = 1; next }
        /^# <<< test-with-gpu\.sh VFIO <<<$/ { skip = 0; next }
        skip { next }
        /^[[:space:]]*MODULES=\([^)]*\)[[:space:]]*(#.*)?$/ {
            line = $0
            sub(/^[[:space:]]*MODULES=\(/, "", line)
            sub(/\)[[:space:]]*(#.*)?$/, "", line)
            n = split(line, mods, /[[:space:]]+/)
            out = ""
            for (i = 1; i <= n; i++) {
                m = mods[i]
                if (m == "" || m == "vfio_pci" || m == "vfio-pci" || m == "vfio" || m == "vfio_iommu_type1" || m == "vfio-iommu-type1") {
                    continue
                }
                out = (out == "" ? m : out " " m)
            }
            print "MODULES=(" out ")"
            next
        }
        { print }
    ' "$conf" > "$tmp_conf"

    if ! cmp -s "$conf" "$tmp_conf"; then
        as_root cp "$tmp_conf" "$conf"
        echo "   ✅ Removed VFIO modules from $conf ($(grep -E '^[[:space:]]*MODULES=' "$conf" | tail -1))"
    fi
    rm -f "$tmp_conf"
}

# ==============================================================================
# SETUP MODE
# ==============================================================================
run_setup() {
    local target_user
    target_user=$(get_target_user)
    local gpu_pci=""
    gpu_pci=$(detect_gpu_pci || true)
    if [[ -z "$gpu_pci" ]]; then
        echo "❌ Error: Could not detect RX 550 GPU. Specify with --pci <addr> (e.g. --pci 01:00.0)."
        exit 1
    fi

    local ids_csv
    ids_csv=$(collect_vfio_ids_csv "$gpu_pci")

    echo "============================================================"
    echo "🛠️  Setting up Host for Non-Root RX 550 GPU Passthrough"
    echo "============================================================"
    echo "👤 User:      $target_user"
    echo "🎮 GPU PCI:   $gpu_pci"
    echo "🔖 VFIO IDs:  $ids_csv"
    echo "🐧 Kernel:    $(uname -r)"
    echo "============================================================"
    echo ""

    # Prompt sudo credentials up front
    as_root true

    # Step 1: Packages (QEMU Desktop + OVMF + DKMS/build deps)
    if [[ $SKIP_PACKAGES -eq 0 ]]; then
        echo "=== [1/5] Installing QEMU (with GTK UI), OVMF, and DKMS prerequisites ==="
        local pkgs=(qemu-desktop edk2-ovmf dkms git base-devel)
        # Ensure matching kernel headers for current kernel if known
        local krel
        krel=$(uname -r)
        if [[ "$krel" == *"-cachyos-lts"* ]]; then
            pkgs+=(linux-cachyos-lts-headers)
        elif [[ "$krel" == *"-cachyos"* ]]; then
            pkgs+=(linux-cachyos-headers)
        elif [[ "$krel" == *"-lts"* ]]; then
            pkgs+=(linux-lts-headers)
        elif [[ "$krel" == *"-zen"* ]]; then
            pkgs+=(linux-zen-headers)
        else
            pkgs+=(linux-headers)
        fi
        as_root pacman -S --needed --noconfirm "${pkgs[@]}"
        echo "✅ Packages ready."
        echo ""
    else
        echo "=== [1/5] Skipping package installation (--skip-packages) ==="
        echo ""
    fi

    # Step 2: vendor-reset-dkms-git
    if [[ $SKIP_VENDOR_RESET -eq 0 ]]; then
        echo "=== [2/5] Installing & configuring vendor-reset-dkms-git (Polaris reset fix) ==="
        install_vendor_reset "$target_user" "$gpu_pci"
        echo ""
    else
        echo "=== [2/5] Skipping vendor-reset (--skip-vendor-reset) ==="
        echo ""
    fi

    # Step 3: VFIO modprobe + mkinitcpio early binding
    echo "=== [3/5] Configuring early VFIO binding (modprobe.d + mkinitcpio.conf) ==="
    cat << EOF | as_root tee /etc/modprobe.d/vfio.conf >/dev/null
# Managed by test-with-gpu.sh — bind RX 550 (${ids_csv}) to vfio-pci before amdgpu/snd_hda_intel
# disable_idle_d3=1 prevents Linux 6.x from suspending idle Polaris GPUs into D3hot/D3cold
# (which causes invalid 0x0000 VBIOS ROM reads and amdgpu probe error -22).
options vfio-pci ids=${ids_csv} disable_idle_d3=1
softdep vfio-pci pre: vendor-reset
softdep amdgpu pre: vfio-pci
softdep radeon pre: vfio-pci
softdep snd_hda_intel pre: vfio-pci
EOF
    echo "✅ Wrote /etc/modprobe.d/vfio.conf"

    configure_mkinitcpio_vfio
    echo ""

    # Step 4: Bootloader kernel parameters
    echo "=== [4/5] Configuring bootloader kernel parameters ==="
    configure_bootloader "$ids_csv"
    echo ""

    # Step 5: Non-root VFIO access (kvm group + udev + limits.d + systemd user.conf.d)
    echo "=== [5/5] Configuring non-root VFIO access (udev, kvm group, unlimited memlock) ==="
    if ! id -nG "$target_user" | grep -qw kvm; then
        as_root usermod -aG kvm "$target_user"
        echo "✅ Added $target_user to group 'kvm'"
    else
        echo "✅ $target_user is already in group 'kvm'"
    fi

    cat << 'EOF' | as_root tee /etc/udev/rules.d/10-vfio.rules >/dev/null
# Managed by test-with-gpu.sh — allow members of 'kvm' group non-root VFIO access
SUBSYSTEM=="vfio", OWNER="root", GROUP="kvm", MODE="0660"
EOF
    echo "✅ Wrote /etc/udev/rules.d/10-vfio.rules"

    as_root mkdir -p /etc/security/limits.d
    cat << 'EOF' | as_root tee /etc/security/limits.d/99-vfio.conf >/dev/null
# Managed by test-with-gpu.sh — allow VFIO DMA memory pinning for non-root QEMU
@kvm soft memlock unlimited
@kvm hard memlock unlimited
EOF
    echo "✅ Wrote /etc/security/limits.d/99-vfio.conf"

    as_root mkdir -p /etc/systemd/user.conf.d
    cat << 'EOF' | as_root tee /etc/systemd/user.conf.d/99-vfio-memlock.conf >/dev/null
# Managed by test-with-gpu.sh — ensure GUI/Wayland/X11 terminal sessions inherit unlimited memlock
[Manager]
DefaultLimitMEMLOCK=infinity
EOF
    echo "✅ Wrote /etc/systemd/user.conf.d/99-vfio-memlock.conf"

    as_root udevadm control --reload-rules
    as_root udevadm trigger --subsystem-match=vfio 2>/dev/null || as_root udevadm trigger
    echo "✅ Reloaded udev rules."
    echo ""

    # Attempt to cache a clean VBIOS ROM now if the GPU is currently readable
    local def_rom
    def_rom=$(default_rom_path "$gpu_pci")
    if is_valid_vbios_rom "$def_rom"; then
        echo "✅ Cached VBIOS ROM already valid: $def_rom"
    else
        echo "💾 Attempting to dump & verify RX 550 VBIOS ROM ($def_rom)..."
        if ! dump_vbios_rom "$gpu_pci" "$def_rom" "$target_user" 1; then
            echo "ℹ️  VBIOS ROM not readable right now (GPU likely in D3hot from an earlier VM run)."
            echo "   After cold-rebooting, run './test-with-gpu.sh --dump-rom' BEFORE launching a VM."
        fi
    fi
    echo ""

    echo "============================================================"
    echo "✅ Host VFIO setup complete!"
    echo "============================================================"
    echo "🔄 A HOST COLD REBOOT (power off -> power on) IS REQUIRED for:"
    if [[ ! -e /sys/firmware/acpi/tables/DMAR ]]; then
        echo "   1. Enabling Intel VT-d in BIOS (Gigabyte H410M H: Settings -> IO Ports -> VT-d -> Enabled)"
    fi
    echo "   - Activating intel_iommu=on iommu=pt vfio-pci.disable_idle_d3=1 and early vfio-pci binding"
    echo "   - Loading the patched vendor-reset module (PCI_D0 post-reset) and resetting Polaris hardware state"
    echo "   - Applying 'kvm' group membership and unlimited memlock limit"
    echo ""
    echo "After cold-rebooting, verify & cache VBIOS ROM with:"
    echo "   ./test-with-gpu.sh --status"
    echo "   ./test-with-gpu.sh --dump-rom"
    echo "Then launch your VM with:"
    echo "   ./test-with-gpu.sh desktop             # Hybrid mode (GTK window + RX 550)"
    echo "   ./test-with-gpu.sh desktop --gpu-only  # Physical monitor plugged into RX 550"
}

# ==============================================================================
# REVERT MODE
# ==============================================================================
run_revert() {
    echo "🧹 Removing host VFIO drop-in files managed by test-with-gpu.sh..."
    as_root true
    local files=(
        /etc/modprobe.d/vfio.conf
        /etc/mkinitcpio.conf.d/vfio.conf
        /etc/udev/rules.d/10-vfio.rules
        /etc/udev/rules.d/99-vendor-reset.rules
        /etc/security/limits.d/99-vfio.conf
        /etc/systemd/user.conf.d/99-vfio-memlock.conf
        /etc/modules-load.d/vendor-reset.conf
    )
    local f
    for f in "${files[@]}"; do
        if [[ -f "$f" ]]; then
            as_root rm -f "$f"
            echo "   ✅ Removed $f"
        fi
    done

    revert_mkinitcpio_vfio

    echo "🔄 Rebuilding initramfs (mkinitcpio -P)..."
    as_root mkinitcpio -P
    as_root udevadm control --reload-rules
    as_root udevadm trigger
    echo ""
    echo "✅ Drop-in files removed."
    echo "ℹ️  Remember to also remove 'intel_iommu=on iommu=pt vfio-pci.ids=...' from your bootloader config"
    echo "   (backups were saved with a '.vfio.bak' suffix), then reboot to return the RX 550 to amdgpu."
}

# ==============================================================================
# RUN MODE (launch VM via test.sh with RX 550 GPU passthrough)
# ==============================================================================
run_vm() {
    local gpu_pci=""
    gpu_pci=$(detect_gpu_pci || true)
    if [[ -z "$gpu_pci" ]]; then
        echo "❌ Error: RX 550 GPU not detected. Use --pci <addr> if passing a different GPU."
        exit 1
    fi

    # Quick pre-flight before handing off to test.sh
    if [[ ! -L "/sys/bus/pci/devices/$gpu_pci/iommu_group" ]]; then
        echo "❌ IOMMU is not active on this host yet."
        echo ""
        run_status || true
        exit 1
    fi

    if ! command -v qemu-system-x86_64 &>/dev/null; then
        echo "❌ qemu-system-x86_64 is not installed. Run: ./test-with-gpu.sh --setup"
        exit 1
    fi

    # Check if user is in kvm in /etc/group but not active in current shell
    local target_user
    target_user=$(get_target_user)
    if [[ $EUID -ne 0 ]] && id -nG "$target_user" 2>/dev/null | grep -qw kvm && ! id -nG | grep -qw kvm; then
        echo "⚠️  '$target_user' is in group 'kvm', but this shell predates the change."
        echo "   Please log out and back in (or reboot) for non-root VFIO access."
        exit 1
    fi

    # Warn if Polaris D3 protections are not yet active
    if [[ -f /sys/module/vfio_pci/parameters/disable_idle_d3 ]]; then
        local d3_val
        d3_val=$(< /sys/module/vfio_pci/parameters/disable_idle_d3)
        if [[ "$d3_val" != "Y" && "$d3_val" != "1" ]]; then
            echo "⚠️  Warning: vfio_pci.disable_idle_d3 is N; RX 550 may fail with invalid 0x0000 VBIOS ROM."
            echo "   Run './test-with-gpu.sh --setup --skip-packages' and cold-reboot to fix."
        fi
    fi

    if vendor_reset_has_d3hot_bug; then
        echo "⚠️  Warning: installed vendor-reset still puts RX 550 into PCI_D3hot after reset."
        echo "   Run './test-with-gpu.sh --setup --skip-packages' to patch/rebuild DKMS and cold-reboot."
    fi

    # Ensure vendor-reset device_specific is active when module is loaded
    if grep -q '^vendor_reset ' /proc/modules 2>/dev/null && [[ -f "/sys/bus/pci/devices/$gpu_pci/reset_method" ]]; then
        local rmethod
        rmethod=$(< "/sys/bus/pci/devices/$gpu_pci/reset_method")
        if [[ "$rmethod" != *"device_specific"* ]]; then
            echo "⚠️  vendor-reset is loaded, but reset_method is '$rmethod' (not 'device_specific')."
            echo "   To enable clean RX 550 resets: echo device_specific | sudo tee /sys/bus/pci/devices/$gpu_pci/reset_method"
        fi
    fi

    local gpu_flag=()
    if [[ $GPU_ONLY -eq 1 ]]; then
        gpu_flag=(--gpu-only)
    elif [[ -n "$GPU_PCI_OVERRIDE" ]]; then
        gpu_flag=("--gpu=$gpu_pci")
    else
        gpu_flag=(--gpu)
    fi

    if [[ -n "$ROM_FILE_OVERRIDE" ]]; then
        gpu_flag+=("--romfile=$ROM_FILE_OVERRIDE")
    fi

    exec "$SCRIPT_DIR/test.sh" "$TARGET" "${gpu_flag[@]}" "${PASS_ARGS[@]}"
}

# ==============================================================================
# ARGUMENT PARSING
# ==============================================================================
while [[ $# -gt 0 ]]; do
    case "$1" in
        --help|-h)
            show_help
            exit 0
            ;;
        --status|--check)
            MODE="status"
            shift
            ;;
        --setup|--install)
            MODE="setup"
            shift
            ;;
        --dump-rom)
            MODE="dump-rom"
            if [[ -n "${2:-}" && "$2" != -* ]]; then
                DUMP_ROM_OUT="$2"
                shift 2
            else
                shift
            fi
            ;;
        --dump-rom=*)
            MODE="dump-rom"
            DUMP_ROM_OUT="${1#--dump-rom=}"
            shift
            ;;
        --revert|--uninstall)
            MODE="revert"
            shift
            ;;
        --gpu-only)
            GPU_ONLY=1
            shift
            ;;
        --pci)
            if [[ -z "${2:-}" ]]; then
                echo "❌ Error: --pci requires a PCI address (e.g. 01:00.0)"
                exit 1
            fi
            GPU_PCI_OVERRIDE="$2"
            shift 2
            ;;
        --pci=*)
            GPU_PCI_OVERRIDE="${1#--pci=}"
            shift
            ;;
        --romfile)
            if [[ -z "${2:-}" ]]; then
                echo "❌ Error: --romfile requires a path to a VBIOS ROM file"
                exit 1
            fi
            ROM_FILE_OVERRIDE="$2"
            shift 2
            ;;
        --romfile=*)
            ROM_FILE_OVERRIDE="${1#--romfile=}"
            shift
            ;;
        --skip-vendor-reset)
            SKIP_VENDOR_RESET=1
            shift
            ;;
        --skip-packages)
            SKIP_PACKAGES=1
            shift
            ;;
        --)
            shift
            PASS_ARGS+=(--)
            PASS_ARGS+=("$@")
            break
            ;;
        -*)
            PASS_ARGS+=("$1")
            shift
            ;;
        *)
            if [[ $TARGET_SET -eq 0 && "$MODE" == "run" ]]; then
                TARGET="$1"
                TARGET_SET=1
            else
                PASS_ARGS+=("$1")
            fi
            shift
            ;;
    esac
done

case "$MODE" in
    status)   run_status ;;
    setup)    run_setup ;;
    dump-rom) run_dump_rom ;;
    revert)   run_revert ;;
    run)      run_vm ;;
esac
