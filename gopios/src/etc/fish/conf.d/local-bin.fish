# Ensure ~/.local/bin is always in PATH for all fish shells (even if created mid-session)
if not contains -- "$HOME/.local/bin" $PATH
    set -gx PATH "$HOME/.local/bin" $PATH
end
