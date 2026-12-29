#!/bin/sh
# DAG (~/.local/bin) and Nix profile PATH + daemon environment for all login shells (GopiOS)
export NIX_REMOTE=daemon
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
case ":$PATH:" in
    *":$HOME/.nix-profile/bin:"*) ;;
    *) export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH" ;;
esac
