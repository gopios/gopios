# Ensure XDG_RUNTIME_DIR is exported for fish shells if active systemd user runtime directory exists
if test -z "$XDG_RUNTIME_DIR" -a -d "/run/user/"(id -u)
    set -gx XDG_RUNTIME_DIR "/run/user/"(id -u)
end
