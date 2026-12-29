# Working with Compilers and Language Toolchains on GopiOS

GopiOS utilizes a **hybrid package management architecture**:
* **Pacman**: Manages the base operating system, Linux kernel, display drivers, desktop environment (KDE Plasma), core system services, and native libraries.
* **Nix**: Manages developer compilers, language runtimes, project dependencies, and toolchains (Go, Node.js, Rust, etc.).

By delegating compilers and language runtimes to Nix instead of pre-installing them through Pacman, GopiOS achieves:
1. **Significantly Smaller ISO & Base Footprint**: Eliminating monolithic toolchains (`rust`, `lld`, `compiler-rt`, `go`, `nodejs`) saves over **670 MB** of uncompressed disk space on the target machine and shrinks the live ISO image by over **160 MB**.
2. **Multi-Version Flexibility**: Pacman forces a single rolling-release compiler version. With Nix, you can install or switch between different language versions (e.g., Go 1.22 vs. 1.24, Node 18 vs. 22, Rust stable vs. nightly) without version conflicts or system package breakage.
3. **Reproducible Development**: Projects can define their exact dependencies in a `flake.nix` so anyone checking out the repository gets the exact same compiler and library versions.

---

## Quick Verification

GopiOS has the multi-user `nix-daemon` service pre-configured and enabled. To verify your environment:

```bash
# Check if nix is in PATH and responsive
nix --version

# Check the status of the background Nix daemon
systemctl status nix-daemon.service
```

> [!NOTE]
> GopiOS configures `trusted-users = root @wheel` in `/etc/nix/nix.conf`. Because your default user is in the `wheel` group, you have full privileges to build flakes and use binary caches without permission restrictions.

---

## Option A: Ephemeral & Per-Project Environments (Recommended)

In modern Nix workflows, compilers are not installed globally into `/usr/bin` or the user profile. Instead, you spin up isolated shells only when working on a project. When you exit the shell, your system remains completely clean.

### 1. Ad-Hoc Shells (`nix shell`)

Launch a temporary shell with the desired compiler ready in `$PATH`:

```bash
# Enter a shell with Go
nix shell nixpkgs#go

# Enter a shell with Node.js 22 LTS & npm
nix shell nixpkgs#nodejs_22

# Enter a shell with Rust compiler and Cargo
nix shell nixpkgs#rustc nixpkgs#cargo

# Combine multiple compilers in a single session:
nix shell nixpkgs#go nixpkgs#nodejs_22 nixpkgs#rustc nixpkgs#cargo
```

You can also run one-off commands directly without opening an interactive shell:
```bash
nix shell nixpkgs#go --command go version
nix shell nixpkgs#nodejs_22 --command node -v
nix shell nixpkgs#rustc --command rustc --version
```

### 2. Specifying Specific Language Versions

Unlike Pacman which only provides the latest package version, Nix allows pinning previous or specific releases:

```bash
# Go versions
nix shell nixpkgs#go_1_22
nix shell nixpkgs#go_1_23

# Node.js versions
nix shell nixpkgs#nodejs_18
nix shell nixpkgs#nodejs_20
nix shell nixpkgs#nodejs_22
```

---

### 3. Declarative Project Environments (`flake.nix`)

For team projects or repositories, add a `flake.nix` in the root of your project. This guarantees that every developer and CI pipeline uses identical toolchain versions.

#### Example: Go Development Flake
```nix
# flake.nix
{
  description = "Go Development Environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            go
            gopls
            golangci-lint
          ];
        };
      });
}
```

#### Example: Node.js / TypeScript Flake
```nix
# flake.nix
{
  description = "Node.js Development Environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            nodejs_22
            corepack
            nodePackages.typescript
          ];
        };
      });
}
```

#### Example: Rust Development Flake
```nix
# flake.nix
{
  description = "Rust Development Environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            rustc
            cargo
            rustfmt
            clippy
            rust-analyzer
          ];
        };
      });
}
```

#### Entering the Environment
Inside the project directory, run:
```bash
nix develop
```
All specified tools, linters, and language servers become available in your current subshell.

#### Automatic Activation with `direnv`
If you use `direnv`, create a `.envrc` in the project root:
```bash
echo "use flake" > .envrc
direnv allow
```
The environment will automatically activate whenever you `cd` into the project directory!

---

## Option B: Global User Profile (`nix profile`)

If you prefer having compilers permanently available across all terminal sessions and GUI applications, you can install them into your persistent Nix user profile (`~/.nix-profile/bin`).

### 1. Using the Official `dag dev` Utility

Developer toolchain management is integrated directly into **DAG** (GopiOS's official system & package utility).

#### Interactive GUI / TUI Mode
Simply run `dag` (or open **DAG** from the Application Launcher / Desktop):
```bash
dag
```
Select **"Developer Tools & Compilers (Go, Node.js, Rust via Nix)"** to graphically view status, install toolchains with live progress in Konsole, upgrade packages, or clean disk space.

#### Quick CLI Commands
You can run subcommands directly from your terminal using `dag dev`:

```bash
# View current status of developer tools and Nix daemon
dag dev status

# Install all standard compilers (Go, Node.js 22 LTS, Rustc, Cargo)
dag dev install all

# Or install individual toolchains:
dag dev install go
dag dev install node
dag dev install rust

# Upgrade all Nix-installed toolchains to their latest revisions
dag dev update

# Reclaim disk space by cleaning old generations & optimizing Nix store
dag dev clean

# Quick ephemeral dev shell (Option A shortcut):
dag dev shell go
dag dev shell rust
dag dev shell all
```

---

### 2. Manual `nix profile` Commands

You can also manage your profile directly via the Nix CLI:

```bash
# Install Go, Node.js 22, and Rust
nix profile install nixpkgs#go nixpkgs#nodejs_22 nixpkgs#rustc nixpkgs#cargo

# List all packages installed in your profile
nix profile list

# Upgrade installed packages
nix profile upgrade '.*'

# Remove a package (find index number using 'nix profile list')
nix profile remove <INDEX_OR_FLAKE_REF>
```

---

## Other Language Ecosystems on GopiOS

* **Python**: GopiOS pre-installs Python and **`uv`** (an extremely fast Python package and virtual environment manager).
  ```bash
  uv venv
  source .venv/bin/activate
  uv pip install <package>
  # Or run scripts directly with dependencies:
  uv run script.py
  ```
* **C / C++**: `base-devel`, `gcc`, and `make` remain installed via Pacman. This ensures that DKMS kernel modules (such as `virtualbox-host-dkms` or `v4l2loopback`) can build against your active kernel without needing Nix. For user C/C++ projects, you can also use `nix shell nixpkgs#clang` or `nix shell nixpkgs#cmake`.
* **Containerized Toolchains**: GopiOS includes **Podman**, **Distrobox**, and **BoxBuddy**. If a project requires a complete Ubuntu, Fedora, or Alpine rootfs, you can launch a container integrated with your desktop:
  ```bash
  distrobox create --name ubuntu-dev --image ubuntu:latest
  distrobox enter ubuntu-dev
  ```

---

## Maintenance & Disk Optimization

Nix keeps older versions of packages so you can roll back at any time. To free up disk space:

```bash
# Delete all older Nix generations and unreferenced store paths
nix-collect-garbage -d

# Optimize store by hardlinking duplicate files
nix store optimise
```

---

## Troubleshooting

### `command not found: nix`
Ensure the Nix profile script has been sourced in your active shell:
```bash
source /etc/profile.d/nix-daemon.sh
```
*(On new terminal logins, this is automatically sourced).*

### Permission Denied when accessing `/nix`
Ensure `nix-daemon.service` is running:
```bash
sudo systemctl restart nix-daemon.service
```
And verify that your user belongs to the `wheel` group:
```bash
groups
```
Since `/etc/nix/nix.conf` contains `trusted-users = root @wheel`, all `wheel` users can communicate with the daemon.
