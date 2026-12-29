#!/bin/bash
set -e  # Exit on any error

BATCH_FILE=$(mktemp)
cat > "$BATCH_FILE" << 'EOF'
Key-Type: EDDSA
Key-Curve: ed25519
Key-Usage: sign
Subkey-Type: ECDH
Subkey-Curve: cv25519
Subkey-Usage: encrypt
Name-Real: REPLACE_NAME
Name-Email: REPLACE_EMAIL
Expire-Date: 0
%no-protection
%commit
EOF

# Get user info safely
USER_NAME=$(getent passwd "$(whoami)" | cut -d: -f5 | cut -d, -f1)
USER_EMAIL="$(whoami)@$(hostname)"

# Sanitize inputs (basic sanitization)
USER_NAME=${USER_NAME:-$(whoami)}
USER_EMAIL=$(echo "$USER_EMAIL" | tr -d '\n' | cut -c-100)

# Replace placeholders
sed -i "s/REPLACE_NAME/$USER_NAME/g" "$BATCH_FILE"
sed -i "s/REPLACE_EMAIL/$USER_EMAIL/g" "$BATCH_FILE"

mkdir -p "$HOME/Documents/osDocs"
gpg --batch --generate-key "$BATCH_FILE"
gpg --armor --export "$USER_EMAIL" > "$HOME/Documents/$USER_NAME-gpg_public-key.asc"
if [ -f /opt/gpg-info.md ]; then
    cp -f /opt/gpg-info.md "$HOME/Documents/gpg-info.md"
    cp -f /opt/gpg-info.md "$HOME/Documents/osDocs/gpg-info.md"
fi
if [ -f /opt/osDocs/shortcuts.md ]; then
    cp -f /opt/osDocs/shortcuts.md "$HOME/Documents/osDocs/shortcuts.md"
fi
# Remove any leftover desktop copies
rm -f "$HOME/Desktop/$USER_NAME-gpg_public-key.asc" "$HOME/Desktop/gpg-info.md"

# Cleanup
rm -f "$BATCH_FILE"
rm ~/.config/autostart/gpg-first-run.desktop
# echo "✓ Temporary files cleaned up"