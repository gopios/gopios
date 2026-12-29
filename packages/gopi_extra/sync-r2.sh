#!/bin/bash
set -euo pipefail

# Manage and sync [gopi_extra] on Cloudflare R2 without downloading the entire
# 1 GB+ repo on every update.
#
# Usage:
#   ./packages/gopi_extra/sync-r2.sh --list
#   ./packages/gopi_extra/sync-r2.sh --push [--dry-run] [--keep-old]
#   ./packages/gopi_extra/sync-r2.sh --remove <pkgname> [pkgname2 ...] [--dry-run]

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# R2 access (rclone remote "r2g") from /home/kar/p/gopi/privateFolder/r2.env unless already set.
if [ -z "${RCLONE_CONFIG_R2G_TYPE:-}" ]; then
    for _r2env in "$SCRIPT_DIR/../../../privateFolder/r2.env" "$SCRIPT_DIR/../../privateFolder/r2.env"; do
        if [ -f "$_r2env" ]; then
            set -a; . "$_r2env"; set +a
            break
        fi
    done
fi
# rclone from /home/kar/p/gopi/privateFolder/bin when it is there.
for _rclone_dir in "$SCRIPT_DIR/../../../privateFolder/bin" "$SCRIPT_DIR/../../privateFolder/bin"; do
    [ -x "$_rclone_dir/rclone" ] && PATH="$_rclone_dir:$PATH" && break
done
PKGS_DIR="$SCRIPT_DIR/pkgs"
PUSHED_DIR="$PKGS_DIR/pushed"
R2_REMOTE="${R2_REMOTE:-r2g:/gopi-os/gopi-2-5/gopi_extra/os/x86_64}"
REPO_NAME="gopi_extra"

for cmd in rclone repo-add repo-remove python3; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required command '$cmd' not found." >&2
        exit 1
    fi
done

MODE=""
DRY_RUN=0
KEEP_OLD=0
REMOVE_PKGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --push)
            MODE="push"
            shift
            ;;
        --list)
            MODE="list"
            shift
            ;;
        --remove)
            MODE="remove"
            shift
            while [ $# -gt 0 ] && [[ "$1" != --* ]]; do
                REMOVE_PKGS+=("$1")
                shift
            done
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --keep-old)
            KEEP_OLD=1
            shift
            ;;
        -h|--help)
            sed -n '4,10p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument '$1'" >&2
            exit 1
            ;;
    esac
done

if [ -z "$MODE" ]; then
    MODE="push"
fi

WORK_DIR="$(mktemp -d "$SCRIPT_DIR/.work.XXXXXX")"
cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

fetch_db() {
    echo "==> Fetching ${REPO_NAME}.db.tar.gz and ${REPO_NAME}.files.tar.gz from R2..."
    rclone copyto "$R2_REMOTE/${REPO_NAME}.db.tar.gz" "$WORK_DIR/${REPO_NAME}.db.tar.gz"
    rclone copyto "$R2_REMOTE/${REPO_NAME}.files.tar.gz" "$WORK_DIR/${REPO_NAME}.files.tar.gz"
}

if [ "$MODE" = "list" ]; then
    fetch_db
    python3 - "$WORK_DIR/${REPO_NAME}.db.tar.gz" <<'EOF'
import sys, tarfile

db_path = sys.argv[1]
rows = []
with tarfile.open(db_path, "r:*") as tf:
    for m in tf.getmembers():
        if m.name.endswith("/desc"):
            data = tf.extractfile(m).read().decode("utf-8", errors="replace")
            info = {}
            key = None
            for line in data.splitlines():
                if line.startswith("%") and line.endswith("%"):
                    key = line[1:-1]
                    info[key] = []
                elif key and line != "":
                    info[key].append(line)
            rows.append((
                info["NAME"][0],
                info["VERSION"][0],
                int(info.get("CSIZE", ["0"])[0]),
                info["FILENAME"][0],
            ))

rows.sort()
total = sum(r[2] for r in rows)
print(f"Packages in gopi_extra.db ({len(rows)} total, {total/1e6:.1f} MB):")
for name, ver, csize, fn in rows:
    print(f"  {name:32s} {ver:28s} {csize/1e6:7.2f} MB  {fn}")
EOF
    exit 0
fi

if [ "$MODE" = "remove" ]; then
    if [ "${#REMOVE_PKGS[@]}" -eq 0 ]; then
        echo "ERROR: --remove requires at least one package name." >&2
        exit 1
    fi
    fetch_db

    python3 - "$WORK_DIR/${REPO_NAME}.db.tar.gz" "$WORK_DIR/delete_files.txt" "${REMOVE_PKGS[@]}" <<'EOF'
import sys, tarfile

db_path, out_path, *targets = sys.argv[1:]
target_set = set(targets)
found = {}
with tarfile.open(db_path, "r:*") as tf:
    for m in tf.getmembers():
        if m.name.endswith("/desc"):
            data = tf.extractfile(m).read().decode("utf-8", errors="replace")
            info = {}
            key = None
            for line in data.splitlines():
                if line.startswith("%") and line.endswith("%"):
                    key = line[1:-1]
                    info[key] = []
                elif key and line != "":
                    info[key].append(line)
            name = info["NAME"][0]
            if name in target_set:
                found[name] = info["FILENAME"][0]

missing = sorted(target_set - set(found.keys()))
if missing:
    print(f"ERROR: Package(s) not found in gopi_extra.db: {', '.join(missing)}", file=sys.stderr)
    sys.exit(1)

with open(out_path, "w") as f:
    for name in sorted(found):
        print(f"  Will remove: {name} ({found[name]})")
        f.write(found[name] + "\n")
EOF

    repo-remove "$WORK_DIR/${REPO_NAME}.db.tar.gz" "${REMOVE_PKGS[@]}"
    rm -f "$WORK_DIR/${REPO_NAME}.db" "$WORK_DIR/${REPO_NAME}.files" "$WORK_DIR"/*.old
    cp "$WORK_DIR/${REPO_NAME}.db.tar.gz" "$WORK_DIR/${REPO_NAME}.db"
    cp "$WORK_DIR/${REPO_NAME}.files.tar.gz" "$WORK_DIR/${REPO_NAME}.files"

    RCLONE_FLAGS=(--no-traverse -v)
    [ "$DRY_RUN" -eq 1 ] && RCLONE_FLAGS+=(--dry-run)

    echo "==> Uploading updated repo DB to R2 first..."
    rclone copy "$WORK_DIR/" "$R2_REMOTE/" \
        --include "${REPO_NAME}.db" \
        --include "${REPO_NAME}.db.tar.gz" \
        --include "${REPO_NAME}.files" \
        --include "${REPO_NAME}.files.tar.gz" \
        "${RCLONE_FLAGS[@]}"

    echo "==> Deleting removed package archive(s) from R2..."
    rclone delete "$R2_REMOTE/" --files-from-raw "$WORK_DIR/delete_files.txt" "${RCLONE_FLAGS[@]}"
    echo "==> Done."
    exit 0
fi

# MODE == push
mkdir -p "$PKGS_DIR" "$PUSHED_DIR"
shopt -s nullglob
PKG_FILES=("$PKGS_DIR"/*.pkg.tar.zst)
shopt -u nullglob

if [ "${#PKG_FILES[@]}" -eq 0 ]; then
    echo "No .pkg.tar.zst files staged in $PKGS_DIR. Nothing to push."
    exit 0
fi

echo "==> Found ${#PKG_FILES[@]} staged package(s) in $PKGS_DIR:"
for f in "${PKG_FILES[@]}"; do
    echo "    $(basename "$f") ($(du -h "$f" | cut -f1))"
done

fetch_db

# Record existing DB package -> filename map BEFORE repo-add so we can prune superseded versions on R2
python3 - "$WORK_DIR/${REPO_NAME}.db.tar.gz" "$WORK_DIR/before_map.json" <<'EOF'
import sys, tarfile, json

db_path, out_path = sys.argv[1], sys.argv[2]
mapping = {}
with tarfile.open(db_path, "r:*") as tf:
    for m in tf.getmembers():
        if m.name.endswith("/desc"):
            data = tf.extractfile(m).read().decode("utf-8", errors="replace")
            info = {}
            key = None
            for line in data.splitlines():
                if line.startswith("%") and line.endswith("%"):
                    key = line[1:-1]
                    info[key] = []
                elif key and line != "":
                    info[key].append(line)
            mapping[info["NAME"][0]] = info["FILENAME"][0]
with open(out_path, "w") as f:
    json.dump(mapping, f)
EOF

echo "==> Updating ${REPO_NAME}.db.tar.gz and ${REPO_NAME}.files.tar.gz with repo-add..."
repo-add "$WORK_DIR/${REPO_NAME}.db.tar.gz" "${PKG_FILES[@]}"

# Replace symlinks with real files because R2/S3 does not preserve symlinks
rm -f "$WORK_DIR/${REPO_NAME}.db" "$WORK_DIR/${REPO_NAME}.files" "$WORK_DIR"/*.old
cp "$WORK_DIR/${REPO_NAME}.db.tar.gz" "$WORK_DIR/${REPO_NAME}.db"
cp "$WORK_DIR/${REPO_NAME}.files.tar.gz" "$WORK_DIR/${REPO_NAME}.files"

# Determine superseded old .pkg.tar.zst filenames on R2
python3 - "$WORK_DIR/before_map.json" "$WORK_DIR/${REPO_NAME}.db.tar.gz" "$WORK_DIR/old_files.txt" <<'EOF'
import sys, tarfile, json

before_path, db_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
with open(before_path) as f:
    before = json.load(f)

after = {}
with tarfile.open(db_path, "r:*") as tf:
    for m in tf.getmembers():
        if m.name.endswith("/desc"):
            data = tf.extractfile(m).read().decode("utf-8", errors="replace")
            info = {}
            key = None
            for line in data.splitlines():
                if line.startswith("%") and line.endswith("%"):
                    key = line[1:-1]
                    info[key] = []
                elif key and line != "":
                    info[key].append(line)
            after[info["NAME"][0]] = info["FILENAME"][0]

superseded = []
for name, old_fn in before.items():
    new_fn = after.get(name)
    if new_fn and new_fn != old_fn:
        superseded.append(old_fn)
        print(f"  Superseded on R2: {old_fn} -> {new_fn}")

with open(out_path, "w") as f:
    for fn in superseded:
        f.write(fn + "\n")
EOF

RCLONE_FLAGS=(--no-traverse -v)
[ "$DRY_RUN" -eq 1 ] && RCLONE_FLAGS+=(--dry-run)

echo "==> Step 1/3: Uploading new package archive(s) to R2..."
for f in "${PKG_FILES[@]}"; do
    rclone copyto "$f" "$R2_REMOTE/$(basename "$f")" "${RCLONE_FLAGS[@]}"
done

echo "==> Step 2/3: Uploading updated repo databases to R2..."
rclone copy "$WORK_DIR/" "$R2_REMOTE/" \
    --include "${REPO_NAME}.db" \
    --include "${REPO_NAME}.db.tar.gz" \
    --include "${REPO_NAME}.files" \
    --include "${REPO_NAME}.files.tar.gz" \
    "${RCLONE_FLAGS[@]}"

if [ "$KEEP_OLD" -eq 0 ] && [ -s "$WORK_DIR/old_files.txt" ]; then
    echo "==> Step 3/3: Removing superseded old package file(s) from R2..."
    rclone delete "$R2_REMOTE/" --files-from-raw "$WORK_DIR/old_files.txt" "${RCLONE_FLAGS[@]}"
else
    echo "==> Step 3/3: No superseded old package files to delete."
fi

if [ "$DRY_RUN" -eq 0 ]; then
    for f in "${PKG_FILES[@]}"; do
        mv -f "$f" "$PUSHED_DIR/$(basename "$f")"
    done
    echo "==> Moved pushed package(s) to $PUSHED_DIR."
fi

echo "==> Sync to $R2_REMOTE complete!"
