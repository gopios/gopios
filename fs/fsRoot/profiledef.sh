#!/usr/bin/env bash
# shellcheck disable=SC2034

iso_name="gopios"
iso_label="GOPI"
iso_publisher="GopiOS <https://siliconpin.com/gopios>"
iso_application="GopiOS installer"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d.%H%M)"
install_dir="gopios"
buildmodes=('iso')
bootmodes=('uefi.systemd-boot')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-no-exports')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '-19')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/root"]="0:0:750"
  # ["/root/.gnupg"]="0:0:700"
  ["/root/install.sh"]="0:0:755"
  ["/root/customize_airootfs.sh"]="0:0:755"
  ["/usr/local/bin/install-gopios"]="0:0:755"
  ["/usr/bin/install-gopios"]="0:0:755"
  ["/usr/local/bin/gopios-autorun-installer"]="0:0:755"
  ["/etc/profile.d/gopios-autorun.sh"]="0:0:755"
  ["/etc/xdg/autostart/gopios-installer-autorun.desktop"]="0:0:755"
  ["/usr/local/bin/windows-installer"]="0:0:755"
  ["/usr/bin/windows-installer"]="0:0:755"
  ["/usr/lib/systemd/user-environment-generators/90-gopios-gpu-priority"]="0:0:755"
  ["/etc/xdg/plasma-workspace/env/90-gopios-gpu-priority.sh"]="0:0:755"
)
