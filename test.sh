#!/bin/bash
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TMP_BASE="${GOPIOS_TMP_DIR:-$(cd "$SCRIPT_DIR/.." && pwd -P)/tmp}"
OUT_DIR="$TMP_BASE/out"

show_help() {
    cat << 'HELPEOF'
Usage: ./test.sh [target] [options] [-- extra qemu args...]

Targets:
  latest (default)   Most recently built ISO in ../tmp/out
  desktop            Latest desktop ISO
  server             Latest server ISO
  nvidia             Latest nvidia ISO
  <path/to/file.iso> Specific ISO file

Options:
  --iso, -i          Boot from installer ISO (default via test.sh)
  --disk, -d         Boot from installed virtual disk
  --gpu              Enable GPU passthrough (auto-detects AMD RX 550 1002:67ff)
  --gpu=<pci_addr>   Enable GPU passthrough for a specific PCI address (e.g. 01:00.0)
  --gpu-only         GPU passthrough with -vga none (for monitor plugged into the RX 550)
  --romfile=<path>   Pass explicit VBIOS ROM file to vfio-pci (auto-detects ../tmp/out/vm/vbios-*.rom)
  --no-gpu           Disable GPU passthrough even if VFIO is ready
  --help, -h         Show this help message

Note: Without --gpu/--no-gpu, passthrough activates automatically when the RX 550
      is bound to vfio-pci and /dev/vfio/<group> is accessible.
HELPEOF
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    show_help
    exit 0
fi

TARGET="latest"
if [[ -n "${1:-}" && "$1" != -* ]]; then
    TARGET="$1"
    shift
fi

if [[ -f "$TARGET" ]]; then
    ISO_FILE="$TARGET"
elif [[ "$TARGET" == "server" ]]; then
    ISO_FILE=$(find "$OUT_DIR" -name "*server*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
elif [[ "$TARGET" == "desktop" ]]; then
    ISO_FILE=$(find "$OUT_DIR" -name "*desktop*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
elif [[ "$TARGET" == "nvidia" ]]; then
    ISO_FILE=$(find "$OUT_DIR" -name "*nvidia*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
else
    ISO_FILE=$(find "$OUT_DIR" -name "*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
fi

if [[ ! -f "$ISO_FILE" ]]; then
    echo "❌ Error: ISO file not found: $ISO_FILE"
    exit 1
fi

ISO_FILE_ABS="$(realpath "$ISO_FILE")"
ISO_NAME="$(basename "$ISO_FILE_ABS")"
ISO_BASENAME="$(basename "$ISO_FILE_ABS" .iso)"
ISO_SIZE="$(du -h "$ISO_FILE_ABS" | cut -f1)"

if ! command -v qemu-system-x86_64 &>/dev/null; then
    echo "❌ Error: qemu-system-x86_64 is not installed."
    echo "💡 You can test using VirtualBox by running: ./test-vbox.sh $TARGET"
    echo "   Or install QEMU with: sudo pacman -S qemu-system-x86 qemu-system-x86-firmware edk2-ovmf"
    exit 1
fi

# Locate UEFI firmware (OVMF)
OVMF_PATH=""
for path in \
    "/usr/share/edk2/x64/OVMF.4m.fd" \
    "/usr/share/ovmf/x64/OVMF.4m.fd" \
    "/usr/share/edk2-ovmf/x64/OVMF.fd" \
    "/usr/share/ovmf/x64/OVMF.fd" \
    "/usr/share/edk2/ovmf/OVMF.fd" \
    "/usr/share/qemu/OVMF.fd"; do
    if [[ -f "$path" ]]; then
        OVMF_PATH="$path"
        break
    fi
done

if [[ -z "$OVMF_PATH" ]]; then
    echo "⚠️  Warning: UEFI firmware (OVMF) not found. GopiOS requires UEFI to boot."
    echo "   Install it with: sudo pacman -S edk2-ovmf"
fi

# Create dedicated VM directory inside ../tmp/out/vm/ named after the ISO
VM_DIR="$OUT_DIR/vm/$ISO_BASENAME"
mkdir -p "$VM_DIR"

DISK_FILE="$VM_DIR/${ISO_BASENAME}.qcow2"

echo "=========================================="
echo "📁 VM Directory:  $VM_DIR"
echo "🔍 Found ISO:      $ISO_NAME ($ISO_SIZE)"
echo "💿 Virtual disk:   $(basename "$DISK_FILE")"
echo "=========================================="

# Create or reuse virtual disk
if [[ ! -f "$DISK_FILE" ]]; then
    if [[ -f "$OUT_DIR/${ISO_BASENAME}.qcow2" ]]; then
        echo "📦 Migrating existing virtual disk from $OUT_DIR to $VM_DIR..."
        mv "$OUT_DIR/${ISO_BASENAME}.qcow2" "$DISK_FILE"
    elif [[ -f "$SCRIPT_DIR/out/${ISO_BASENAME}.qcow2" ]]; then
        echo "📦 Migrating existing virtual disk from out/ to $VM_DIR..."
        mv "$SCRIPT_DIR/out/${ISO_BASENAME}.qcow2" "$DISK_FILE"
    elif [[ -f "$SCRIPT_DIR/$ISO_BASENAME/${ISO_BASENAME}.qcow2" ]]; then
        echo "📦 Migrating existing virtual disk from ./$ISO_BASENAME/ to $VM_DIR..."
        mv "$SCRIPT_DIR/$ISO_BASENAME/${ISO_BASENAME}.qcow2" "$DISK_FILE"
    elif [[ -f "$SCRIPT_DIR/${ISO_BASENAME}.qcow2" ]]; then
        echo "📦 Migrating existing virtual disk to $VM_DIR..."
        mv "$SCRIPT_DIR/${ISO_BASENAME}.qcow2" "$DISK_FILE"
    else
        echo "💿 Creating virtual disk (25GB)..."
        if command -v qemu-img &>/dev/null; then
            qemu-img create -f qcow2 "$DISK_FILE" 25G
        else
            echo "⚠️  qemu-img not found; creating sparse raw disk instead..."
            truncate -s 25G "$DISK_FILE"
        fi
        echo "✅ Virtual disk created: $DISK_FILE"
    fi
else
    echo "💿 Using existing virtual disk: $DISK_FILE"
    echo "💾 Disk size: $(du -h "$DISK_FILE" | cut -f1)"
fi

# Generate settings.json
SETTINGS_FILE="$VM_DIR/settings.json"
cat << EOF > "$SETTINGS_FILE"
{
  "vm_name": "$ISO_BASENAME",
  "created_at": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "iso": {
    "name": "$ISO_NAME",
    "path": "$ISO_FILE_ABS",
    "size": "$ISO_SIZE"
  },
  "disk": {
    "file": "$(basename "$DISK_FILE")",
    "path": "$DISK_FILE",
    "format": "qcow2",
    "size": "25G"
  },
  "hardware": {
    "arch": "x86_64",
    "ram": "4G",
    "cpus": 4,
    "cpu_model": "host",
    "vga": "virtio",
    "display": "gtk",
    "gpu_passthrough": {
      "auto_detect": "1002:67ff (AMD Radeon RX 550)",
      "default_pci": "0000:01:00.0",
      "flags": ["--gpu", "--gpu=<pci>", "--gpu-only", "--romfile=<path>", "--no-gpu"]
    }
  },
  "firmware": {
    "type": "uefi",
    "ovmf_path": "${OVMF_PATH:-none}"
  },
  "network": {
    "type": "user",
    "device": "virtio-net-pci"
  }
}
EOF
echo "⚙️  Saved VM configuration: $SETTINGS_FILE"

# Generate run.sh launcher inside the VM directory
RUN_SCRIPT="$VM_DIR/run.sh"
cat << 'RUNEOF' > "$RUN_SCRIPT"
#!/bin/bash
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
VM_NAME="%%VM_NAME%%"
DISK_FILE="$SCRIPT_DIR/%%DISK_BASENAME%%"
ISO_FILE="%%ISO_FILE_ABS%%"
OVMF_PATH="%%OVMF_PATH%%"

show_help() {
    cat << 'HELPEOF'
Usage: ./run.sh [options] [-- extra qemu args...]

Options:
  --iso, -i          Boot from installer ISO
  --disk, -d         Boot from installed virtual disk
  --gpu              Enable GPU passthrough (auto-detects AMD RX 550 1002:67ff)
  --gpu=<pci_addr>   Enable GPU passthrough for a specific PCI address (e.g. 01:00.0)
  --gpu-only         GPU passthrough with -vga none (for monitor plugged into the RX 550)
  --romfile=<path>   Pass explicit VBIOS ROM file to vfio-pci (auto-detects ../tmp/out/vm/vbios-*.rom)
  --no-gpu           Disable GPU passthrough even if VFIO is ready
  --help, -h         Show this help message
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

detect_rx550_pci() {
    local dev vendor device class
    for dev in /sys/bus/pci/devices/*; do
        [[ -d "$dev" ]] || continue
        read -r vendor < "$dev/vendor" 2>/dev/null || continue
        read -r device < "$dev/device" 2>/dev/null || continue
        if [[ "$vendor" == "0x1002" && "$device" == "0x67ff" ]]; then
            basename "$dev"
            return 0
        fi
    done
    # Fallback: check 0000:01:00.0 if it is a VGA/3D controller
    if [[ -d "/sys/bus/pci/devices/0000:01:00.0" ]]; then
        read -r class < "/sys/bus/pci/devices/0000:01:00.0/class" 2>/dev/null || true
        if [[ "$class" == 0x0300* || "$class" == 0x0302* ]]; then
            echo "0000:01:00.0"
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

is_valid_vbios_rom() {
    local rom_path="$1"
    [[ -f "$rom_path" && -r "$rom_path" ]] || return 1
    local sz sig
    sz=$(stat -c%s "$rom_path" 2>/dev/null || echo 0)
    (( sz >= 32768 )) || return 1
    sig=$(od -An -tx1 -N2 "$rom_path" 2>/dev/null | tr -d ' \n')
    [[ "$sig" == "55aa" ]]
}

print_vfio_setup_guide() {
    local ids="${1:-1002:67ff,1002:aae0}"
    cat << EOF

📋 Host setup required for RX 550 VFIO GPU passthrough:
  1. Enable Intel VT-d in BIOS (Gigabyte H410M H: Settings -> IO Ports -> VT-d: Enabled).
  2. Add kernel parameters to your bootloader entry:
       intel_iommu=on iommu=pt vfio-pci.ids=${ids} vfio-pci.disable_idle_d3=1
  3. Add VFIO modules to /etc/mkinitcpio.conf (before amdgpu if listed):
       MODULES=(vfio_pci vfio vfio_iommu_type1 ...)
     Then rebuild initramfs:
       sudo mkinitcpio -P
  4. Reboot, then verify with:
       lspci -nnk -s 01:00
     (Both 01:00.0 and 01:00.1 should show: Kernel driver in use: vfio-pci)
  5. Optional: allow non-root VFIO access without sudo:
       echo 'SUBSYSTEM=="vfio", GROUP="kvm", MODE="0660"' | sudo tee /etc/udev/rules.d/10-vfio.rules
       sudo udevadm control --reload-rules && sudo udevadm trigger
     (Ensure your user is in the 'kvm' group and memlock limit is >= 4G, or run with 'sudo -E'.)
  Tip: For RX 550 (Polaris), run './test-with-gpu.sh --setup' and './test-with-gpu.sh --dump-rom' after a cold boot.
EOF
}

# Parse CLI arguments
BOOT_MODE="auto"
GPU_MODE="auto"
GPU_PCI_INPUT=""
ROM_FILE_INPUT=""
EXTRA_QEMU_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --help|-h)
            show_help
            exit 0
            ;;
        --iso|-i)
            BOOT_MODE="iso"
            shift
            ;;
        --disk|-d)
            BOOT_MODE="disk"
            shift
            ;;
        --gpu)
            GPU_MODE="on"
            if [[ -n "${2:-}" && "$2" =~ ^(0000:)?[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
                GPU_PCI_INPUT="$2"
                shift 2
            else
                shift
            fi
            ;;
        --gpu=*)
            GPU_MODE="on"
            GPU_PCI_INPUT="${1#--gpu=}"
            shift
            ;;
        --gpu-only)
            GPU_MODE="only"
            shift
            ;;
        --romfile)
            if [[ -z "${2:-}" ]]; then
                echo "❌ Error: --romfile requires a path to a VBIOS ROM file"
                exit 1
            fi
            ROM_FILE_INPUT="$2"
            shift 2
            ;;
        --romfile=*)
            ROM_FILE_INPUT="${1#--romfile=}"
            shift
            ;;
        --no-gpu)
            GPU_MODE="off"
            shift
            ;;
        --)
            shift
            EXTRA_QEMU_ARGS+=("$@")
            break
            ;;
        *)
            EXTRA_QEMU_ARGS+=("$1")
            shift
            ;;
    esac
done

# Detect acceleration
if [[ -e /dev/kvm ]]; then
    ACCEL="kvm"
else
    ACCEL="tcg"
fi

OVMF_ARGS=()
if [[ -n "$OVMF_PATH" && -f "$OVMF_PATH" ]]; then
    OVMF_ARGS=(-bios "$OVMF_PATH")
fi

BOOT_ARGS=("-boot" "order=c,menu=on")
CDROM_ARGS=()
DISK_SIZE_MB=$(du -m "$DISK_FILE" 2>/dev/null | cut -f1)

# If configured ISO was deleted or moved, find latest matching ISO in out/
if [[ ! -f "$ISO_FILE" ]]; then
    FALLBACK_ISO=$(find "$SCRIPT_DIR/../.." -maxdepth 2 -name "*$(echo "$VM_NAME" | cut -d'-' -f2)*.iso" 2>/dev/null | head -1)
    if [[ -n "$FALLBACK_ISO" && -f "$FALLBACK_ISO" ]]; then
        ISO_FILE="$FALLBACK_ISO"
    fi
fi

if [[ "$BOOT_MODE" == "iso" ]]; then
    echo "📀 Booting from ISO..."
    BOOT_ARGS=("-boot" "order=d,menu=on")
    if [[ -f "$ISO_FILE" ]]; then
        CDROM_ARGS=(-cdrom "$ISO_FILE")
    else
        echo "❌ Error: Installer ISO not found: $ISO_FILE"
        exit 1
    fi
elif [[ "$BOOT_MODE" == "disk" ]]; then
    echo "💿 Booting from installed disk..."
    BOOT_ARGS=("-boot" "order=c,menu=on")
elif [ "${DISK_SIZE_MB:-0}" -lt 50 ]; then
    echo "ℹ️  Virtual disk has not been installed yet (${DISK_SIZE_MB:-0} MB). Booting from installer ISO..."
    BOOT_ARGS=("-boot" "order=d,menu=on")
    if [[ -f "$ISO_FILE" ]]; then
        CDROM_ARGS=(-cdrom "$ISO_FILE")
    else
        echo "❌ Error: Virtual disk is empty and installer ISO not found ($ISO_FILE)."
        echo "   Please specify an existing ISO: ./test.sh <path-to-iso>"
        exit 1
    fi
else
    echo "💿 Booting from installed disk..."
    BOOT_ARGS=("-boot" "order=c,menu=on")
fi

# Configure GPU passthrough (VFIO)
MACHINE_ARGS=()
DISPLAY_ARGS=(-vga virtio -display gtk)
GPU_ARGS=()
GPU_STATUS="Virtual GPU (virtio-vga)"

if [[ "$GPU_MODE" != "off" ]]; then
    GPU_PCI=""
    if [[ -n "$GPU_PCI_INPUT" ]]; then
        GPU_PCI=$(normalize_pci_addr "$GPU_PCI_INPUT")
        if [[ -z "$GPU_PCI" ]]; then
            echo "❌ Error: Invalid PCI address: $GPU_PCI_INPUT (expected e.g. 01:00.0 or 0000:01:00.0)"
            exit 1
        fi
    else
        GPU_PCI=$(detect_rx550_pci || true)
    fi

    if [[ -z "$GPU_PCI" || ! -d "/sys/bus/pci/devices/$GPU_PCI" ]]; then
        if [[ "$GPU_MODE" == "on" || "$GPU_MODE" == "only" ]]; then
            echo "❌ Error: Target passthrough GPU not found${GPU_PCI:+ ($GPU_PCI)}."
            exit 1
        fi
    else
        IOMMU_LINK="/sys/bus/pci/devices/$GPU_PCI/iommu_group"
        if [[ ! -L "$IOMMU_LINK" ]]; then
            if [[ "$GPU_MODE" == "on" || "$GPU_MODE" == "only" ]]; then
                echo "❌ Error: IOMMU is not enabled for $GPU_PCI (no IOMMU groups in /sys/kernel/iommu_groups)."
                print_vfio_setup_guide "1002:67ff,1002:aae0"
                exit 1
            else
                echo "ℹ️  RX 550 detected ($GPU_PCI) but IOMMU is disabled — using virtual GPU (pass --gpu for setup steps)."
            fi
        else
            IOMMU_GROUP=$(basename "$(readlink "$IOMMU_LINK")")
            VFIO_GROUP_DEV="/dev/vfio/$IOMMU_GROUP"
            GROUP_DEVICES=()
            UNBOUND_DEVICES=()
            VFIO_IDS=()

            for dev_path in "/sys/kernel/iommu_groups/$IOMMU_GROUP/devices/"*; do
                dev=$(basename "$dev_path")
                if is_pci_bridge "$dev"; then
                    continue
                fi
                GROUP_DEVICES+=("$dev")
                VFIO_IDS+=("$(pci_vendor_device "$dev")")
                drv=$(pci_driver "$dev")
                if [[ "$drv" != "vfio-pci" ]]; then
                    UNBOUND_DEVICES+=("$dev ($(pci_vendor_device "$dev")) -> $drv")
                fi
            done

            IDS_CSV=$(IFS=,; echo "${VFIO_IDS[*]}")

            if [[ ${#UNBOUND_DEVICES[@]} -gt 0 ]]; then
                if [[ "$GPU_MODE" == "on" || "$GPU_MODE" == "only" ]]; then
                    echo "❌ Error: Devices in IOMMU group $IOMMU_GROUP are not bound to vfio-pci:"
                    for item in "${UNBOUND_DEVICES[@]}"; do
                        echo "   - $item"
                    done
                    print_vfio_setup_guide "$IDS_CSV"
                    exit 1
                else
                    echo "ℹ️  RX 550 detected ($GPU_PCI, IOMMU group $IOMMU_GROUP) but not bound to vfio-pci — using virtual GPU (pass --gpu for setup steps)."
                fi
            elif [[ ! -r "$VFIO_GROUP_DEV" || ! -w "$VFIO_GROUP_DEV" ]]; then
                if [[ "$GPU_MODE" == "on" || "$GPU_MODE" == "only" ]]; then
                    echo "❌ Error: No read/write permission on $VFIO_GROUP_DEV."
                    echo "   Run with 'sudo -E' to preserve display env, or add a udev rule:"
                    echo "     echo 'SUBSYSTEM==\"vfio\", GROUP=\"kvm\", MODE=\"0660\"' | sudo tee /etc/udev/rules.d/10-vfio.rules"
                    echo "     sudo udevadm control --reload-rules && sudo udevadm trigger"
                    exit 1
                else
                    echo "ℹ️  RX 550 bound to vfio-pci, but $VFIO_GROUP_DEV is not writable — using virtual GPU (run with 'sudo -E' or add udev rule)."
                fi
            else
                # All VFIO checks passed — build Q35 PCIe passthrough arguments
                MACHINE_ARGS=(-machine q35)
                GPU_ARGS=(-device pcie-root-port,id=pcie_gpu,bus=pcie.0,slot=1,chassis=1)

                GPU_SLOT="${GPU_PCI%.*}"
                SIBLING_FUNCS=()
                OTHER_DEVS=()
                for dev in "${GROUP_DEVICES[@]}"; do
                    if [[ "$dev" == "$GPU_PCI" ]]; then
                        continue
                    elif [[ "${dev%.*}" == "$GPU_SLOT" ]]; then
                        SIBLING_FUNCS+=("$dev")
                    else
                        OTHER_DEVS+=("$dev")
                    fi
                done

                GPU_VD=$(pci_vendor_device "$GPU_PCI")
                GPU_ROM_FILE=""
                if [[ -n "$ROM_FILE_INPUT" ]]; then
                    if is_valid_vbios_rom "$ROM_FILE_INPUT"; then
                        GPU_ROM_FILE="$(realpath "$ROM_FILE_INPUT")"
                    else
                        echo "❌ Error: Invalid or unreadable VBIOS ROM file: $ROM_FILE_INPUT (expected >=32KB with 0x55aa header)"
                        exit 1
                    fi
                else
                    for candidate_rom in \
                        "$SCRIPT_DIR/../vbios-${GPU_VD/:/-}.rom" \
                        "$SCRIPT_DIR/vbios-${GPU_VD/:/-}.rom"; do
                        if is_valid_vbios_rom "$candidate_rom"; then
                            GPU_ROM_FILE="$(realpath "$candidate_rom")"
                            break
                        fi
                    done
                fi

                ROM_OPT="rombar=1"
                if [[ -n "$GPU_ROM_FILE" ]]; then
                    ROM_OPT="rombar=1,romfile=$GPU_ROM_FILE"
                fi

                if [[ ${#SIBLING_FUNCS[@]} -gt 0 ]]; then
                    GPU_ARGS+=(-device "vfio-pci,host=$GPU_PCI,bus=pcie_gpu,addr=0x0,multifunction=on,${ROM_OPT}")
                    for sib in "${SIBLING_FUNCS[@]}"; do
                        func="${sib##*.}"
                        GPU_ARGS+=(-device "vfio-pci,host=$sib,bus=pcie_gpu,addr=0x0.$func")
                    done
                else
                    GPU_ARGS+=(-device "vfio-pci,host=$GPU_PCI,bus=pcie_gpu,addr=0x0,${ROM_OPT}")
                fi

                extra_slot=2
                for other in "${OTHER_DEVS[@]}"; do
                    GPU_ARGS+=(
                        -device "pcie-root-port,id=pcie_extra_${extra_slot},bus=pcie.0,slot=${extra_slot},chassis=${extra_slot}"
                        -device "vfio-pci,host=$other,bus=pcie_extra_${extra_slot},addr=0x0"
                    )
                    extra_slot=$((extra_slot + 1))
                done

                if [[ "$GPU_MODE" == "only" ]]; then
                    DISPLAY_ARGS=(-vga none -display gtk)
                    GPU_STATUS="Passthrough ONLY (${GROUP_DEVICES[*]}, IOMMU group $IOMMU_GROUP, -vga none)"
                else
                    DISPLAY_ARGS=(-vga virtio -display gtk)
                    GPU_STATUS="Passthrough + VirtIO GTK (${GROUP_DEVICES[*]}, IOMMU group $IOMMU_GROUP)"
                fi
                if [[ -n "$GPU_ROM_FILE" ]]; then
                    GPU_STATUS="$GPU_STATUS [ROM: $(basename "$GPU_ROM_FILE")]"
                fi

                if [[ -f /sys/module/vfio_pci/parameters/disable_idle_d3 ]]; then
                    D3_PARAM=$(< /sys/module/vfio_pci/parameters/disable_idle_d3)
                    if [[ "$D3_PARAM" != "Y" && "$D3_PARAM" != "1" ]]; then
                        echo "⚠️  Warning: vfio_pci.disable_idle_d3 is disabled; Polaris GPUs can lose their VBIOS ROM in D3hot."
                        echo "   Run './test-with-gpu.sh --setup --skip-packages' and cold-reboot to fix."
                    fi
                fi

                if [[ -z "$OVMF_PATH" ]]; then
                    echo "⚠️  Warning: UEFI firmware (OVMF) is strongly recommended for AMD RX 550 passthrough."
                fi

                if [[ $EUID -ne 0 ]]; then
                    MEMLOCK_KB=$(ulimit -l 2>/dev/null || echo "unlimited")
                    if [[ "$MEMLOCK_KB" =~ ^[0-9]+$ && "$MEMLOCK_KB" -lt 4194304 ]]; then
                        echo "⚠️  Warning: max locked memory (ulimit -l = ${MEMLOCK_KB} KB) is below 4GB RAM."
                        echo "   If QEMU fails with VFIO_MAP_DMA, raise memlock in /etc/security/limits.conf or run with 'sudo -E'."
                    fi
                fi
            fi
        fi
    fi
fi

echo ""
echo "🚀 Launching VM: $VM_NAME"
echo "📀 ISO:       ${ISO_FILE:-none}"
echo "💿 Disk:      $DISK_FILE"
echo "🎯 Accel:     $ACCEL"
if [[ -n "$OVMF_PATH" ]]; then
    echo "🛡️  Firmware:  UEFI ($OVMF_PATH)"
else
    echo "⚠️  Firmware:  SeaBIOS (Legacy - may not boot UEFI ISOs)"
fi
echo "🎮 GPU:       $GPU_STATUS"
echo "💻 Hardware:  4GB RAM, 4 CPU cores"
echo ""
echo "Press Ctrl+Alt+G to release mouse capture"
echo "Press Ctrl+Alt to capture mouse again"
echo ""

exec qemu-system-x86_64 \
  "${MACHINE_ARGS[@]}" \
  "${OVMF_ARGS[@]}" \
  "${CDROM_ARGS[@]}" \
  -drive "file=$DISK_FILE,if=virtio" \
  -m 4G \
  -smp 4 \
  -accel "$ACCEL" \
  -cpu host \
  "${DISPLAY_ARGS[@]}" \
  "${GPU_ARGS[@]}" \
  "${BOOT_ARGS[@]}" \
  -netdev user,id=net0 \
  -device virtio-net-pci,netdev=net0 \
  -rtc base=utc \
  -usb \
  -device usb-tablet \
  "${EXTRA_QEMU_ARGS[@]}"
RUNEOF

sed -i "s|%%VM_NAME%%|$ISO_BASENAME|g" "$RUN_SCRIPT"
sed -i "s|%%DISK_BASENAME%%|$(basename "$DISK_FILE")|g" "$RUN_SCRIPT"
sed -i "s|%%ISO_FILE_ABS%%|$ISO_FILE_ABS|g" "$RUN_SCRIPT"
sed -i "s|%%OVMF_PATH%%|$OVMF_PATH|g" "$RUN_SCRIPT"
chmod +x "$RUN_SCRIPT"

echo "▶️  Created launcher:      $RUN_SCRIPT"
echo ""
echo "💡 You can re-launch this installed VM directly anytime with:"
echo "   $RUN_SCRIPT              # Boot from installed disk"
echo "   $RUN_SCRIPT --iso        # Boot from ISO (e.g. to reinstall)"
echo "   $RUN_SCRIPT --gpu        # Force RX 550 GPU passthrough (+ GTK display)"
echo "   $RUN_SCRIPT --gpu-only   # RX 550 passthrough only (physical monitor on RX 550)"
echo "   $RUN_SCRIPT --no-gpu     # Force virtual GPU only"
echo ""

# When invoked via test.sh, default to testing the ISO unless an option was specified
LAUNCH_ARGS=(--iso)
for arg in "$@"; do
    if [[ "$arg" == "--disk" || "$arg" == "-d" || "$arg" == "--iso" || "$arg" == "-i" ]]; then
        LAUNCH_ARGS=()
        break
    fi
done

# Launch VM
exec "$RUN_SCRIPT" "${LAUNCH_ARGS[@]}" "$@"
