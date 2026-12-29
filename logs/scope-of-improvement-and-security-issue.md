# GopiOS build and installer: security issues and scope of improvement

Review of 2026-11-17 (commit `fcd61f8`). It covers `build.sh` and `genPak.sh`, the live-image setup (`customize_airootfs.sh`), the installer (`install.sh`), the post-install setup (`setup-gopios.sh`) and the package configuration.

All findings come from reading the code. None was checked on a booted or installed machine.

The installer copies the live image (`airootfs.sfs`) onto the disk, then removes a list of live-only files (`install.sh` around line 666). Anything the live image sets up and that list doesn't remove ends up on every installed system.

## Summary

| # | Issue | Severity |
|---|---|---|
| 1 | Installed systems allow root SSH login, with sshd enabled | **Critical** |
| 2 | Package updates are not signature-checked (`Optional TrustAll`) | **Critical** |
| 3 | Package signing private key is stored unencrypted in the build folder | **High** |
| 4 | Installed systems give wheel users passwordless sudo | **High** |
| 5 | Installed systems keep root autologin on the serial console | **High** |
| 6 | Root and the user share one password | Medium |
| 7 | The package repo is a tenant pod on SiliconPin | Medium |
| 8 | ISO is published without checksum or signature | Medium |
| 9 | Prebuilt binaries in the repo with no source or update path | Low |
| 10 | Live image: empty root password, root SSH, `SigLevel = Never` | Low (live only) |

## 1. Installed systems allow root SSH login, with sshd enabled (Critical)

`customize_airootfs.sh:308-313` enables `sshd` and writes `/etc/ssh/sshd_config.d/permitroot.conf` with `PermitRootLogin yes` and `PermitEmptyPasswords yes`. The installer's cleanup list doesn't remove that file or disable sshd, so every edition, desktop included, boots with SSH open to root. Root's password is the user's password (#6). Anyone on the same network, or on the internet for a server with a public IP, can try that password against root.

- [ ] Add `/mnt/etc/ssh/sshd_config.d/permitroot.conf` to the install cleanup.
- [ ] Desktop editions: run `systemctl disable sshd` in `setup-gopios.sh`, so SSH is off unless the user turns it on.
- [ ] Server edition: keep sshd, but set `PermitRootLogin prohibit-password` and `PermitEmptyPasswords no`. Optionally offer to add an SSH key during install.

## 2. Package updates are not signature-checked (Critical)

The installed `/etc/pacman.conf` comes from `../gopios/src/opt/pacman-gopi.conf`. Every repo in it (`core`, `extra`, `gopi_extra`, `multilib`) uses `SigLevel = Optional TrustAll`, served from `https://gopi-os.siliconpin.in/gopi-2-5/…`. Optional means pacman installs unsigned packages. Anyone who can change the files on that server, or the server itself (#7), can ship root code to every GopiOS machine on its next update. HTTPS protects the download in transit, but it doesn't prove where a package came from.

`setup-gopios.sh` already imports and locally signs the GopiOS key (`B33B…2EBF`), so the trust part is in place.

- [ ] Sign the repo databases and packages with the GopiOS key.
- [ ] Set `SigLevel = Required DatabaseRequired` for the GopiOS repos.
- [ ] For packages taken unchanged from Arch/CachyOS, keep their upstream signatures and keyrings rather than trusting all.
- [ ] Test an update on an installed machine before shipping the change, since a wrong `SigLevel` blocks all updates.

## 3. Package signing private key is stored unencrypted in the build folder (High)

`privateFolder/gopios-private.asc` and `privateFolder/gnupg/` hold the GopiOS signing key. The secret key packets have no passphrase: `gpg --list-packets` shows plain `checksum` packets, with no protection. The folder is in `.gitignore` and has never been committed. But it sits in a working folder on a developer machine, and the file `privateFolder/gopios.gpg` is world-readable. Once #2 is fixed, this key becomes the thing that decides what runs as root on every install.

- [ ] Put a passphrase on the key, or move it to a hardware token.
- [ ] Keep it off the build machine. Sign on a separate signing host, or with an offline subkey used only for signing.
- [ ] Write down a rotation and revocation plan. `gopios-revoked` exists but is empty.

## 4. Installed systems give wheel users passwordless sudo (High)

The installer removes the live image's `10-wheel-nopasswd` (`install.sh:672`). Then `setup-gopios.sh:390-393` writes `%wheel ALL=(ALL:ALL) NOPASSWD: ALL` again on the installed system. Any program running as the user, such as a browser exploit or a malicious npm/pip package, becomes root without a prompt.

- [ ] Keep `%wheel ALL=(ALL:ALL) ALL` (with password) and drop the NOPASSWD file. If some GopiOS tools need root, allow just those commands.

## 5. Installed systems keep root autologin on the serial console (High)

`customize_airootfs.sh:335-341` adds `serial-getty@ttyS0` with `--autologin root`. The cleanup removes the tty1 and tty2 autologin files but not `serial-getty@ttyS0.service.d/autologin.conf`. On VMs and servers with a serial console, which includes most cloud and Proxmox consoles, anyone with console access is root without a password.

- [ ] Add `/mnt/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf` to the install cleanup.
- [ ] Better: make the cleanup a whitelist check. After install, fail if any `autologin` drop-in, `NOPASSWD` sudoers file or live-only file is still present.

## 6. Root and the user share one password (Medium)

`setup-gopios.sh:302` sets root's password to the user's password ("used for root and your user account"). With #1 that is the root SSH password, and the user has no separate root secret. If the installer's password check is ever bypassed, `setup-gopios.sh` also falls back to `1234` (line 19).

- [ ] Lock root (`passwd -l root`) and use sudo. Or ask for a separate root password, for the server edition only.
- [ ] Remove the `1234` fallback. Fail the install if no password was given.

## 7. The package repo is a tenant pod on SiliconPin (Medium)

`gopi-os.siliconpin.in` is served by SiliconPin deployments (`b6b25084fd6b` on i1, `136a72cafbc6` on kar9) under a normal tenant account. Whoever can deploy to, sync or log in to that account can change what every GopiOS machine downloads. Until #2 is fixed, nothing else stands in the way.

- [ ] Fix #2 first. With signed packages, the hosting only affects availability, not trust.
- [ ] Note that `136a72cafbc6` (78 GB) is excluded from backups on kar9.

## 8. ISO is published without checksum or signature (Medium)

`build.sh` writes the ISO to `out/`, but it produces no `sha256sum` and no signature. Users can't check that a downloaded ISO is the one you built.

- [ ] After `mkarchiso`, write `*.iso.sha256` and a detached GPG signature (`*.iso.sig`) with the release key. Publish both and document how to check them.

## 9. Prebuilt binaries in the repo with no source or update path (Low)

`fs/fsRoot/airootfs/usr/lib/libjxl*.so*` and `liblua.so.5.4.8` are committed as binaries, and a Qt-version-patched `hyprland-share-picker` is copied in from `../gopios/src`. They override packaged files, never get security updates, and have no recorded source or build steps.

- [ ] Record where each one comes from and why it's needed.
- [ ] Replace them with packages in the gopi repo (signed, see #2), or drop them when the upstream package works.

## 10. Live image: empty root password, root SSH, `SigLevel = Never` (Low, live session only)

On the live ISO, root and `u1` have empty passwords (`etc/shadow`) and root SSH with an empty password is allowed (#1). That is normal for a live installer on a trusted network, but anyone on the same LAN can get root on a machine booted from the ISO. The offline repo in the ISO (`/root/pacman.conf`) and the build mirror (`pacmanLocalHost.conf`) use `SigLevel = Never`. That's acceptable only because the files come from your own build.

- [ ] Live image: keep sshd disabled by default, or set a random root password and show it on screen.
- [ ] Build mirror: check signatures once the repo is signed (#2).

## Scope of improvement

- **Errors are hidden.** `|| true` appears 21 times in `build.sh`, 52 in `install.sh`, 106 in `setup-gopios.sh` and 67 in `customize_airootfs.sh`. A failed step, such as a missing kernel, a failed `mkinitcpio` or a failed `useradd`, often passes silently and shows up as a machine that won't boot or log in. Keep `|| true` for steps that are truly optional, and make the rest fail the install with a clear message.
- **Check the installed system after install.** Mount the target and check: root can't log in over SSH, there is no NOPASSWD sudo, no autologin drop-ins and no live-only files, the kernel and initramfs are present, and the bootloader entry points at the right root. Show the result before reboot.
- **Automate the tests.** `test.sh` and `test-vbox.sh` boot an ISO, but the install itself isn't scripted. An unattended install mode (config file in place of `dialog`) plus a QEMU run would test every edition after every change.
- **Make builds reproducible.** The build depends on the local mirror state (`pacmanLocalHost.conf`), `../gopios`, `../appimages` and the host's pacman cache. Record the mirror snapshot and the commits of `../gopios`, and stamp them into the ISO (`/etc/gopios-build`).
- **Generate the package lists in one place.** Several near-identical lists (`gopi.packages.all.amd64` and `gopi-desktop.packages.all.amd64` are the same size; `packages.x86_64` is duplicated in `fs/fsRoot/`) are copied between this repo and `../gopios` by `genPak.sh`. Keep one source per edition, generate the rest at build time, and don't commit the generated files.
- **Simplify the editions.** With Hyprland dropped and COSMIC pending (`add-cosmic.todo.md`), desktop and nvidia differ only in drivers. Consider one desktop list plus a small driver overlay.
- **Clear passwords from the install log.** `install.sh` mostly avoids logging passwords; keep it that way. Also scrub `/tmp/install.log` before it's offered for bug reports, since it records disk layout and user names.
- **Watch the ISO size.** `2.5.13-iso-size-improve.md` has the history. Track ISO size per edition in the build output, so growth is seen when it happens.
- **Release process.** Add a short checklist: build, run the tests, check the installed system, then checksum and sign (#8), upload, and tag the commit.

## Suggested order

1. #1 SSH root login, #4 NOPASSWD sudo and #5 serial autologin: small changes to the installer and its cleanup list. Ship them in the next ISO.
2. #2 signed repo, with #3 protecting the key: the largest change, and the most important.
3. #8 ISO checksum and signature, #6 root password.
4. The scope-of-improvement items, starting with the installed-system check and an automated install test.
