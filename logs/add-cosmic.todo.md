# Add COSMIC desktop (todo)

Started 2026-11-17. COSMIC packages are missing or outdated in the repos the build uses, so this waits until they are available.

## Before starting
- [ ] Check that the COSMIC packages (`cosmic` group: `cosmic-session`, `cosmic-comp`, `cosmic-greeter`, …) exist
  and are current in the build's repos: `pacmanLocalHost.conf` (local mirror) and the gopi repo.
- [ ] If they're missing, add them to the gopi repo (build or mirror them), then resync the local mirror.
- [ ] Decide: COSMIC as a session inside the desktop edition (like Hyprland today), or as its own edition.

## Changes (as a session in the desktop edition)
- [ ] `gopios/gopi-desktop.packages.amd64` (and `gopi-nvidia`, if NVIDIA should get it too): add the COSMIC packages.
- [ ] Run `./genPak.sh desktop` to regenerate `../tmp/packages/gopi-desktop.packages.all.amd64`.
- [ ] `packages.x86_64`: add COSMIC to the live image only if the live session should offer it.
- [ ] Display manager: keep SDDM and make sure the COSMIC session file shows up; don't let `cosmic-greeter` take over.
  Check the SDDM autologin session set by the installer (`install.sh`, `setup-gopios.sh`).
- [ ] Check package conflicts with KDE and Hyprland: portals (`xdg-desktop-portal-cosmic` alongside the
  KDE/Hyprland portals), and the polkit agent.
- [ ] `/etc/skel` defaults in `gopios/src`, if COSMIC needs any (touchpad natural scroll, as done for KDE and Hyprland).
- [ ] Watch the ISO size (see `2.5.13-iso-size-improve.md`).

## Test
- [ ] `sudo ./build.sh desktop`, then `./test.sh desktop` / `./test-vbox.sh desktop`.
- [ ] Log in to COSMIC from SDDM, then check screen sharing (portal), polkit prompts, and that KDE and Hyprland still work.
