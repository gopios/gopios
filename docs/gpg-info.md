# GPG Key Quickstart Guide & Information

Welcome to **GopiOS**! During your initial setup, GopiOS automatically generated a personal GPG (GNU Privacy Guard) keypair for your account.

Your public key is saved in your **Documents** folder:
`~/Documents/<username>-gpg_public-key.asc`

A copy of this guide is also accessible offline anytime in:
`~/Documents/osDocs/gpg-info.md` and `~/Documents/gpg-info.md`

---

## 💡 1. Practical Everyday Use Cases for Your GPG Key

Your GPG key provides hardware-grade cryptographic identity and security for your daily development and computing workflows:

### A. Git Commit & Tag Signing ("Verified" Badge)
Cryptographically sign your Git commits and release tags. When pushed to **GitHub**, **GitLab**, or **Gitea**, your commits display a green **Verified** badge, proving to employers and collaborators that the code genuinely originated from you and was not forged.
* **Setup**: Add your public key to GitHub/GitLab and enable `git config --global commit.gpgsign true` (see Section 5 below).
* **Usage**: Git will automatically sign your commits whenever you run `git commit -m "..."`.

### B. Encrypting Sensitive Files & Personal Notes
Protect private files, API tokens, recovery codes, and financial spreadsheets with strong elliptic-curve encryption. Even if someone steals your USB drive or accesses your laptop, encrypted `.gpg` files cannot be read without your private key.
* **Usage**: `gpg --encrypt --recipient $(whoami)@$(hostname) secrets.txt` creates `secrets.txt.gpg`. Decrypt with `gpg --decrypt secrets.txt.gpg > secrets.txt`.

### C. Standard Unix Password Management (`pass`)
GopiOS supports `pass` (the standard Unix password manager). `pass` stores each password inside a GPG-encrypted file within a standard folder hierarchy and optional Git repository.
* **Usage**: Run `pass init $(whoami)@$(hostname)` to initialize your encrypted password store. Add passwords with `pass insert email/work` and retrieve them with `pass email/work` or copy to clipboard with `pass -c email/work`.

### D. Software Release, Script & Archive Signing
If you build open-source software, scripts, or distributable archives (e.g., AppImages, `.tar.zst` packages, PDFs), you can generate a detached cryptographic signature. Anyone downloading your software can verify that the binary was not corrupted or tampered with by malware.
* **Usage**: `gpg --armor --detach-sign release.tar.gz` creates `release.tar.gz.asc`.
* **Verify**: `gpg --verify release.tar.gz.asc release.tar.gz`.

### E. End-to-End Encrypted Communication & Backups
You can exchange public keys with colleagues or friends to send end-to-end encrypted emails via Thunderbird or exchange encrypted archives across cloud storage (Dropbox, Google Drive, Nextcloud) with complete privacy.

---

## 🔐 2. Key Specifications

* **Key Type**: Modern Elliptic Curve Cryptography (ECC)
  * **Signing Key**: Ed25519 (`EDDSA`) — lightning-fast signature generation and verification.
  * **Encryption Subkey**: Cv25519 (`ECDH`) — high-security modern key exchange.
* **Security**: Modern standard offering equivalent or higher security than 4096-bit RSA with a fraction of the computational overhead and compact key sizes.
* **Keyring Storage Location**:
  * Public keyring: `~/.gnupg/pubring.kbx`
  * Secret keys: `~/.gnupg/private-keys-v1.d/`

---

## 🔑 3. Public Key vs. Private Key

* **Public Key (`~/Documents/<username>-gpg_public-key.asc`)**:
  * **Safe to share with anyone.**
  * Upload to GitHub, GitLab, keyservers, or send to colleagues.
  * Others use your public key to verify your digital signatures and send you encrypted files that only you can decrypt.
* **Private Key (stored securely inside `~/.gnupg/`)**:
  * **Keep secret!** Never share or upload your private key.
  * Used exclusively by your local system to sign Git commits, sign files, and decrypt incoming confidential messages.

---

## 🛡️ 4. Adding a Passphrase to Your Key (Recommended)

The initial key was generated without a passphrase for automated setup. To protect your private key with a password so unauthorized persons cannot sign or decrypt if your machine is left unlocked:

```bash
gpg --edit-key $(whoami)@$(hostname)
```

Inside the interactive GPG prompt:
1. Type `passwd` and press **Enter**.
2. Enter your desired new passphrase.
3. Type `save` and press **Enter**.

---

## 🚀 5. Git Commit Signing Setup

To configure Git to sign your commits automatically using this GPG key:

### Step 1: Find your GPG Key ID
```bash
KEY_ID=$(gpg --list-secret-keys --keyid-format=LONG | grep '^sec' | awk '{print $2}' | cut -d/ -f2)
echo "Your Key ID is: $KEY_ID"
```

### Step 2: Configure Git Globally
```bash
git config --global user.signingkey "$KEY_ID"
git config --global commit.gpgsign true
git config --global gpg.program gpg
```

### Step 3: Add Public Key to GitHub or GitLab
1. Display and copy your public key:
   ```bash
   cat ~/Documents/*-gpg_public-key.asc
   ```
2. **GitHub**: Go to **Settings** ➔ **SSH and GPG keys** ➔ **New GPG key**, paste the copied block, and save.
3. **GitLab**: Go to **Preferences** ➔ **GPG Keys**, paste the key, and save.
4. Your future Git commits will now display the **Verified** badge!

---

## 📁 6. Encrypting & Decrypting Files

### Encrypt a file (for yourself):
```bash
# Encrypt document.txt (creates document.txt.gpg)
gpg --encrypt --recipient $(whoami)@$(hostname) document.txt
```

### Decrypt an encrypted file:
```bash
# Decrypt document.txt.gpg
gpg --decrypt document.txt.gpg > decrypted_document.txt
```

### Sign a file without encrypting (detached signature):
```bash
# Generate detached ASCII-armored signature document.pdf.asc
gpg --armor --detach-sign document.pdf

# Verify signature
gpg --verify document.pdf.asc document.pdf
```

---

## 💾 7. Backing Up Your Keypair

To export a secure backup of your private key to an encrypted drive or offline storage:

```bash
# Export secret key
gpg --armor --export-secret-keys $(whoami)@$(hostname) > ~/Documents/my-gpg-private-key.asc

# Export trust database
gpg --export-ownertrust > ~/Documents/gpg-ownertrust.txt
```

> [!CAUTION]
> Store `my-gpg-private-key.asc` strictly offline in a secure location (such as an encrypted USB drive). Anyone with access to your private key can impersonate your identity and decrypt your confidential data.

---

## 🖥️ 8. Graphical Key Management Tools

If you prefer managing keys through a graphical interface:
* **KDE Plasma**: Open **Kleopatra** or **KGpg** from the application launcher.
* **GNOME**: Open **Passwords and Keys** (`seahorse`).
