#!/bin/sh
# Ensure user-local binaries (~/.local/bin) are always in PATH for all login shells
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
