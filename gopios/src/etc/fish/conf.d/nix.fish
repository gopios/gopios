# DAG (~/.local/bin) and Nix profile PATH + daemon environment (system-wide GopiOS)
set -gx NIX_REMOTE daemon
fish_add_path -m ~/.local/bin ~/.nix-profile/bin /nix/var/nix/profiles/default/bin 2>/dev/null || true
