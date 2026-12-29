# 01 — `PATH` and Shell Environment Issues

## 1. `$HOME/.local/bin` Is Missing from `PATH` Across Shells, GUI Sessions, and Fresh Accounts

**Severity:** High (UX / Developer ergonomics)

### Observed Behavior
User-installed binaries placed in `~/.local/bin` (from `pip --user`, `pipx`, `uv`, `cargo`, `curl | sh` installers, custom scripts, etc.) are not reliably found in `PATH`.

### Evidence
Inspection of all system and skeleton shell configuration files shows:

- **`/etc/profile`**: Only appends `/usr/local/sbin`, `/usr/local/bin`, `/usr/bin`. No `$HOME/.local/bin`.
- **`/etc/profile.d/`**: Contains `nix.sh`, `xdg-runtime-dir.sh`, `xdg-menu.sh`, etc., but **no script adding `$HOME/.local/bin`**.
- **`/etc/environment` & `/etc/environment.d/`**: Only `10-xdg-menu.conf` (`XDG_MENU_PREFIX=arch-`). No `PATH` entry for `$HOME/.local/bin`, so systemd user services, desktop launchers (`.desktop`), Rofi, and Waybar scripts do not inherit it.
- **`/etc/bash.bashrc` & `/etc/skel/.bashrc`**: Add `$HOME/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin`, but **not** `$HOME/.local/bin`.
- **`/etc/zsh/zshrc` & `/etc/skel/.zshrc`**: Add Nix paths, but **not** `$HOME/.local/bin`.
- **`/etc/fish/config.fish` & `/etc/fish/conf.d/`**: Contain `nix.fish` and `xdg-runtime-dir.fish`, but **not** `$HOME/.local/bin`.
- **`/etc/skel/.config/fish/config.fish`**: The *only* place `~/.local/bin` appears:
  ```fish
  if test -d ~/.local/bin
      fish_add_path --path ~/.local/bin
  end
  ```
- **`/etc/skel/.local/`**: Only contains `share/` — **`/etc/skel/.local/bin` does not exist**.

### Why This Fails in Practice
1. **Fresh accounts:** Because `/etc/skel/.local/bin` does not exist, `test -d ~/.local/bin` evaluates to false until the user manually creates the directory *and* opens a new fish shell. If an installer creates `~/.local/bin` mid-session, newly installed commands immediately fail with "command not found" in the active shell.
2. **Non-fish shells & scripts:** `bash`, `zsh`, POSIX `sh`, SSH non-interactive commands, and root (`zsh`) never receive `$HOME/.local/bin`.
3. **Graphical sessions & launchers:** Applications launched from KDE Plasma, Hyprland, Rofi, Waybar, or systemd user services never see `$HOME/.local/bin` because neither `/etc/environment.d/` nor `pam_env` nor `/etc/profile.d/` exports it. Furthermore, `/etc/skel/.config/hypr/hyprland.lua` runs:
   ```lua
   hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_MENU_PREFIX XDG_DATA_DIRS")
   ```
   which omits `PATH`.

### Recommended Fix
1. **Create `/etc/skel/.local/bin`** in the base image so new users always start with the directory present.
2. **Add `/etc/profile.d/local-bin.sh`** (covers POSIX `sh`, `bash`, `zsh`, login sessions):
   ```sh
   case ":$PATH:" in
       *":$HOME/.local/bin:"*) ;;
       *) export PATH="$HOME/.local/bin:$PATH" ;;
   esac
   ```
3. **Add `/etc/fish/conf.d/local-bin.fish`** (covers all fish shells without requiring the directory to pre-exist):
   ```fish
   fish_add_path --path --prepend ~/.local/bin
   ```
   (Or keep `mkdir -p` / unconditional prepend; note `fish_add_path` checks existence by default unless configured, so ensuring `/etc/skel/.local/bin` exists or using `set -gx PATH ~/.local/bin $PATH` if not already in `$PATH` avoids the chicken-and-egg issue.)
4. **Add `/etc/environment.d/20-local-bin.conf`** (covers systemd user manager and graphical sessions):
   ```ini
   PATH=${HOME}/.local/bin:${PATH}
   ```
5. **Update `/etc/skel/.config/hypr/hyprland.lua`** to include `PATH` in `dbus-update-activation-environment --systemd`.

---

## 2. Redundant Nix & `XDG_RUNTIME_DIR` Definitions Across 7 Files

**Severity:** Low (Maintainability / Startup overhead)

### Evidence
Nix `PATH` and `NIX_REMOTE=daemon` are configured redundantly in **seven** separate files:
1. `/etc/profile.d/nix-daemon.sh`
2. `/etc/profile.d/nix-daemon.fish` (note: `/etc/profile.d/*.fish` is not sourced by fish!)
3. `/etc/profile.d/nix.sh`
4. `/etc/bash.bashrc` and `/etc/skel/.bashrc`
5. `/etc/zsh/zshrc` and `/etc/skel/.zshrc`
6. `/etc/fish/conf.d/nix.fish`
7. `/etc/skel/.config/fish/conf.d/nix.fish` **and** `/etc/skel/.config/fish/config.fish`

Similarly, `XDG_RUNTIME_DIR` is duplicated across `/etc/profile.d/xdg-runtime-dir.sh`, `/etc/bash.bashrc`, `/etc/skel/.bashrc`, `/etc/zsh/zshrc`, `/etc/skel/.zshrc`, `/etc/fish/conf.d/xdg-runtime-dir.fish`, and `/etc/skel/.config/fish/conf.d/xdg-runtime-dir.fish`.

### Recommended Fix
Consolidate environment setup into `/etc/profile.d/`, `/etc/fish/conf.d/`, and `/etc/environment.d/`, and remove the redundant copies from `/etc/skel/.*` and `/etc/bash.bashrc`/`/etc/zsh/zshrc`.
