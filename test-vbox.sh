#!/bin/bash
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TMP_BASE="${GOPIOS_TMP_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)/tmp}"
OUT_DIR="$TMP_BASE/out"
TARGET="${1:-desktop}"
BOOT_MODE="${2:-efi}"

if [[ -f "$TARGET" ]]; then
    ISO_PATH="$(realpath "$TARGET")"
elif [[ "$TARGET" == "server" ]]; then
    ISO_PATH=$(find "$OUT_DIR" -name "*server*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
elif [[ "$TARGET" == "nvidia" ]]; then
    ISO_PATH=$(find "$OUT_DIR" -name "*nvidia*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
elif [[ "$TARGET" == "desktop" ]]; then
    ISO_PATH=$(find "$OUT_DIR" -name "*desktop*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
else
    ISO_PATH=$(find "$OUT_DIR" -name "*.iso" -type f -exec ls -t {} + 2>/dev/null | head -1)
fi

if [[ -z "$ISO_PATH" || ! -f "$ISO_PATH" ]]; then
    echo "❌ Error: ISO file not found. Build first with: sudo ./build.sh" >&2
    exit 1
fi

ISO_NAME="$(basename "$ISO_PATH")"
if [[ -f "$TARGET" ]]; then
    if [[ "$TARGET" =~ server ]]; then
        VM_NAME="GopiOS_SERVER"
    else
        VM_NAME="GopiOS_DESKTOP"
    fi
else
    VM_NAME="GopiOS_$(echo "$TARGET" | tr '[:lower:]' '[:upper:]')"
fi
VDI_DIR="$HOME/VirtualBox VMs/$VM_NAME"
VDI_PATH="$VDI_DIR/${VM_NAME}.vdi"

echo "=========================================="
echo " Starting VirtualBox VM for GopiOS"
echo " VM Name: $VM_NAME"
echo " ISO:     $ISO_NAME"
echo " Firmware: EFI (UEFI)"
echo "=========================================="

# Clean up any existing VM with the same name
if VBoxManage showvminfo "$VM_NAME" &>/dev/null; then
    echo "==> Stopping existing VM: $VM_NAME..."
    VBoxManage controlvm "$VM_NAME" poweroff 2>/dev/null || true
    for i in {1..10}; do
        STATE=$(VBoxManage showvminfo "$VM_NAME" --machinereadable 2>/dev/null | awk -F'=' '/VMState=/ {gsub(/"/, "", $2); print $2}')
        if [[ "$STATE" == "poweroff" || "$STATE" == "saved" || -z "$STATE" ]]; then
            break
        fi
        sleep 0.5
    done
    sleep 1
    echo "==> Unregistering existing VM..."
    VBoxManage unregistervm "$VM_NAME" --delete 2>/dev/null || true
    sleep 1
fi

# Clean up existing VDI and any stale/inaccessible disk registered in VirtualBox
VBoxManage closemedium disk "$VDI_PATH" --delete 2>/dev/null || VBoxManage closemedium disk "$VDI_PATH" 2>/dev/null || true
rm -f "$VDI_PATH"

for uuid in $(VBoxManage list hdds 2>/dev/null | awk '/UUID:/ {print $2}'); do
    if VBoxManage showmediuminfo disk "$uuid" 2>/dev/null | grep -q "inaccessible"; then
        VBoxManage closemedium disk "$uuid" 2>/dev/null || true
    fi
done

rm -rf "$VDI_DIR"
mkdir -p "$VDI_DIR"

echo "==> Creating VirtualBox VM..."
VBoxManage createvm --name "$VM_NAME" --ostype "ArchLinux_64" --register
sleep 1

echo "==> Configuring VM hardware (4GB RAM, 4 CPUs, EFI firmware)..."
VBoxManage modifyvm "$VM_NAME" \
    --memory 4096 \
    --cpus 4 \
    --vram 128 \
    --graphicscontroller vmsvga \
    --accelerate-3d off \
    --firmware efi \
    --boot1 dvd \
    --boot2 disk \
    --boot3 none \
    --nic1 nat \
    --uart1 0x3F8 4 \
    --uartmode1 file /tmp/vm_serial.log \
    --natpf1 "ssh,tcp,,2222,,22"
rm -f /tmp/vm_serial.log

echo "==> Creating 25GB virtual disk..."
VBoxManage createmedium disk --filename "$VDI_PATH" --size 25600 --format VDI

echo "==> Attaching storage controllers..."
for i in {1..5}; do
    if VBoxManage storagectl "$VM_NAME" --name "SATA" --add sata --controller IntelAhci --portcount 2 2>/dev/null; then
        break
    fi
    sleep 1
done
sleep 1
for i in {1..5}; do
    if VBoxManage storageattach "$VM_NAME" --storagectl "SATA" --port 0 --device 0 --type hdd --medium "$VDI_PATH" 2>/dev/null; then
        break
    fi
    sleep 1
done
VBoxManage storageattach "$VM_NAME" --storagectl "SATA" --port 1 --device 0 --type dvddrive --medium emptydrive 2>/dev/null || true
for i in {1..5}; do
    if VBoxManage storageattach "$VM_NAME" --storagectl "SATA" --port 1 --device 0 --type dvddrive --medium "$ISO_PATH" 2>/dev/null; then
        break
    fi
    sleep 1
done

echo "==> Launching VM..."
sleep 2
for i in {1..5}; do
    if VBoxManage startvm "$VM_NAME"; then
        break
    fi
    echo "Waiting for VM session lock to release..."
    sleep 2
done
echo "✅ VM $VM_NAME launched in VirtualBox!"
