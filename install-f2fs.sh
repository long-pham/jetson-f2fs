#!/bin/bash
#
# install-f2fs.sh — Build and install F2FS + CRC32 kernel modules on NVIDIA Jetson AGX Orin
#
# Tested on: JetPack 6 / L4T R36.x / kernel 5.15.x-tegra
#
# Usage:
#   sudo ./install-f2fs.sh [--format <device>] [--mount <mountpoint>] [--label <label>]
#
# Examples:
#   sudo ./install-f2fs.sh                                          # Build and install modules only
#   sudo ./install-f2fs.sh --format /dev/nvme0n1p1                  # Also format the device
#   sudo ./install-f2fs.sh --format /dev/nvme0n1p1 --mount /data    # Format + mount + fstab
#

set -euo pipefail

# --- Defaults ---
FORMAT_DEV=""
MOUNT_POINT=""
LABEL="data"
OVERPROVISION=1
JOBS=$(nproc)

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[INFO]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# --- Parse args ---
while [[ $# -gt 0 ]]; do
    case "$1" in
        --format)  FORMAT_DEV="$2"; shift 2 ;;
        --mount)   MOUNT_POINT="$2"; shift 2 ;;
        --label)   LABEL="$2"; shift 2 ;;
        --overprovision) OVERPROVISION="$2"; shift 2 ;;
        -h|--help)
            sed -n '2,/^$/p' "$0" | sed 's/^#//; s/^ //'
            exit 0
            ;;
        *) error "Unknown option: $1" ;;
    esac
done

# --- Checks ---
[[ $EUID -ne 0 ]] && error "Must run as root (sudo)"

if ! grep -q "tegra" /proc/version 2>/dev/null; then
    error "This script is for NVIDIA Jetson (Tegra) platforms only"
fi

KVER=$(uname -r)
KBUILD="/lib/modules/${KVER}/build"
KMOD="/lib/modules/${KVER}/kernel"

[[ ! -d "$KBUILD" ]] && error "Kernel headers not found at ${KBUILD}. Install: sudo apt install nvidia-l4t-kernel-headers"

# --- Check if f2fs is already available ---
if modprobe f2fs 2>/dev/null; then
    info "F2FS module already loaded"
    SKIP_BUILD=true
else
    SKIP_BUILD=false
fi

if [[ "$SKIP_BUILD" == "false" ]]; then

    # --- Step 1: Install f2fs-tools ---
    info "Installing f2fs-tools..."
    apt-get update -qq
    apt-get install -y -qq f2fs-tools

    # --- Step 2: Determine L4T version and download kernel source ---
    if [[ ! -f /etc/nv_tegra_release ]]; then
        error "Cannot determine L4T version — /etc/nv_tegra_release not found"
    fi

    L4T_RELEASE=$(sed -n '1s/.*R\([0-9]*\).*/\1/p' /etc/nv_tegra_release)
    L4T_REVISION=$(sed -n '1s/.*REVISION: \([0-9.]*\).*/\1/p' /etc/nv_tegra_release)
    L4T_VER="r${L4T_RELEASE}_release_v${L4T_REVISION}"

    info "Detected L4T ${L4T_VER} / kernel ${KVER}"

    WORK_DIR=$(mktemp -d /tmp/f2fs-build.XXXXXX)
    trap "rm -rf ${WORK_DIR}" EXIT

    SOURCE_URL="https://developer.nvidia.com/downloads/embedded/l4t/${L4T_VER}/sources/public_sources.tbz2"

    info "Downloading L4T kernel source from:"
    info "  ${SOURCE_URL}"
    wget -q --show-progress -O "${WORK_DIR}/public_sources.tbz2" "${SOURCE_URL}" \
        || error "Download failed. Check the URL or download manually from developer.nvidia.com/embedded/jetson-linux"

    info "Extracting kernel source tarball..."
    tar -xjf "${WORK_DIR}/public_sources.tbz2" \
        -C "${WORK_DIR}" \
        Linux_for_Tegra/source/kernel_src.tbz2 \
        --strip-components=2

    # --- Step 3: Find the kernel source path inside the tarball ---
    info "Locating f2fs and crc32 source files..."
    KERNEL_PREFIX=$(tar -tjf "${WORK_DIR}/kernel_src.tbz2" | grep "fs/f2fs/super.c" | head -1 | sed 's|/fs/f2fs/super.c||')

    [[ -z "$KERNEL_PREFIX" ]] && error "Could not find f2fs source in kernel tarball"
    info "Kernel source prefix: ${KERNEL_PREFIX}"

    # Extract f2fs source
    tar -xjf "${WORK_DIR}/kernel_src.tbz2" \
        -C "${WORK_DIR}" \
        "${KERNEL_PREFIX}/fs/f2fs/" \
        "${KERNEL_PREFIX}/crypto/crc32_generic.c"

    # --- Step 4: Build crc32_generic module (f2fs dependency) ---
    if grep -q "CONFIG_CRYPTO_CRC32=y" "${KBUILD}/.config" 2>/dev/null || \
       grep -q "CONFIG_CRYPTO_CRC32=m" "${KBUILD}/.config" 2>/dev/null; then
        info "CRC32 crypto already enabled in kernel config"
    fi

    # Check if crc32 shash is registered in crypto API
    if grep -q "^name.*: crc32$" /proc/crypto 2>/dev/null; then
        info "CRC32 already available in crypto API — skipping build"
    else
        info "Building crc32_generic module..."
        CRC32_BUILD="${WORK_DIR}/crc32_build"
        mkdir -p "${CRC32_BUILD}"
        cp "${WORK_DIR}/${KERNEL_PREFIX}/crypto/crc32_generic.c" "${CRC32_BUILD}/"

        cat > "${CRC32_BUILD}/Makefile" <<EOF
obj-m := crc32_generic.o
KDIR := ${KBUILD}

all:
	make -C \$(KDIR) M=${CRC32_BUILD} -j${JOBS} modules

clean:
	make -C \$(KDIR) M=${CRC32_BUILD} clean
EOF

        make -C "${CRC32_BUILD}" || error "crc32_generic build failed"

        info "Installing crc32_generic module..."
        mkdir -p "${KMOD}/crypto"
        cp "${CRC32_BUILD}/crc32_generic.ko" "${KMOD}/crypto/"
        depmod -a
        modprobe crc32_generic
        info "crc32_generic loaded"
    fi

    # --- Step 5: Build f2fs module ---
    info "Building f2fs module..."
    F2FS_BUILD="${WORK_DIR}/f2fs_build"
    mkdir -p "${F2FS_BUILD}"
    cp "${WORK_DIR}/${KERNEL_PREFIX}/fs/f2fs/"*.c "${F2FS_BUILD}/"
    cp "${WORK_DIR}/${KERNEL_PREFIX}/fs/f2fs/"*.h "${F2FS_BUILD}/"

    # Use the kernel's own Makefile targets but from out-of-tree
    cat > "${F2FS_BUILD}/Makefile" <<EOF
obj-m := f2fs.o

f2fs-y := dir.o file.o inode.o namei.o hash.o super.o inline.o
f2fs-y += checkpoint.o gc.o data.o node.o segment.o recovery.o
f2fs-y += shrinker.o extent_cache.o sysfs.o

KDIR := ${KBUILD}

all:
	make -C \$(KDIR) M=${F2FS_BUILD} -j${JOBS} modules

clean:
	make -C \$(KDIR) M=${F2FS_BUILD} clean
EOF

    make -C "${F2FS_BUILD}" || error "f2fs build failed"

    info "Installing f2fs module..."
    mkdir -p "${KMOD}/fs/f2fs"
    cp "${F2FS_BUILD}/f2fs.ko" "${KMOD}/fs/f2fs/"
    depmod -a
    modprobe f2fs
    info "f2fs loaded"

    # --- Step 6: Persist modules on boot ---
    info "Configuring modules to load on boot..."
    cat > /etc/modules-load.d/f2fs.conf <<EOF
crc32_generic
f2fs
EOF

fi # end SKIP_BUILD

# --- Optional: Format ---
if [[ -n "$FORMAT_DEV" ]]; then
    if ! command -v mkfs.f2fs &>/dev/null; then
        apt-get install -y -qq f2fs-tools
    fi

    if mount | grep -q "$FORMAT_DEV"; then
        warn "${FORMAT_DEV} is mounted — unmounting..."
        umount -l "$FORMAT_DEV" || error "Failed to unmount ${FORMAT_DEV}"
        sleep 2
    fi

    info "Formatting ${FORMAT_DEV} as F2FS (label=${LABEL}, overprovision=${OVERPROVISION}%)..."
    mkfs.f2fs -f -l "${LABEL}" -o "${OVERPROVISION}" -t 1 "${FORMAT_DEV}"
    info "Format complete"
fi

# --- Optional: Mount + fstab ---
if [[ -n "$MOUNT_POINT" ]]; then
    [[ -z "$FORMAT_DEV" ]] && error "--mount requires --format"

    mkdir -p "$MOUNT_POINT"

    info "Mounting ${FORMAT_DEV} at ${MOUNT_POINT}..."
    mount -t f2fs "$FORMAT_DEV" "$MOUNT_POINT"

    FSTAB_ENTRY="LABEL=${LABEL} ${MOUNT_POINT} f2fs noatime,nodiratime,discard,flush_merge,extent_cache,data_flush 0 0"

    if grep -q "$MOUNT_POINT" /etc/fstab; then
        warn "Updating existing fstab entry for ${MOUNT_POINT}"
        sed -i "\|${MOUNT_POINT}|c\\${FSTAB_ENTRY}" /etc/fstab
    else
        info "Adding fstab entry"
        echo "$FSTAB_ENTRY" >> /etc/fstab
    fi

    info "fstab updated"
fi

info "Done!"
echo ""
echo "Verify with:"
echo "  lsmod | grep f2fs"
echo "  cat /proc/crypto | grep -A2 crc32"
[[ -n "$MOUNT_POINT" ]] && echo "  df -Th ${MOUNT_POINT}"
