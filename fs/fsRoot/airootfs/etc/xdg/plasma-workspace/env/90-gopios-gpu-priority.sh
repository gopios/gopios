#!/bin/sh
# Ensure Plasma Wayland uses a passed-through hardware GPU (e.g. AMD RX 550)
# ahead of virtual QEMU display adapters (virtio-gpu) even if systemd user
# environment generators were bypassed.
if [ -z "${KWIN_DRM_DEVICES:-}" ] && [ -x /usr/lib/systemd/user-environment-generators/90-gopios-gpu-priority ]; then
    while IFS='=' read -r k v; do
        [ -n "$k" ] && export "$k=$v"
    done <<EOF
$(/usr/lib/systemd/user-environment-generators/90-gopios-gpu-priority)
EOF
fi
