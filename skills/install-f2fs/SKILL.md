---
name: install-f2fs
description: This skill should be used when the user asks to "install f2fs", "format nvme with f2fs", "build f2fs module", "setup f2fs on jetson", "enable f2fs on jetson", mentions F2FS filesystem support on NVIDIA Jetson AGX Orin or other Jetson platforms, or encounters "unknown filesystem type f2fs" on a Tegra kernel.
tools: Bash, Read
---

# Install F2FS on Jetson AGX Orin

Build and install the F2FS kernel module on NVIDIA Jetson platforms where the stock L4T/JetPack kernel does not include F2FS support.

## Overview

The stock JetPack/L4T kernel has `CONFIG_F2FS_FS` and `CONFIG_CRYPTO_CRC32` disabled. This skill provides an installer script that builds both modules out-of-tree from NVIDIA's published kernel source.

## When This Skill Applies

- User wants to use F2FS filesystem on a Jetson device
- User wants to format an NVMe (or other) drive with F2FS on Jetson
- User encounters "unknown filesystem type 'f2fs'" on a Tegra kernel
- User encounters "Cannot load crc32 driver" when mounting F2FS
- User needs to build f2fs.ko or crc32_generic.ko for a Tegra kernel

## Workflow

### Phase 1: Verify Platform

Confirm the target is a Jetson/Tegra platform:

```bash
grep -q tegra /proc/version && echo "Jetson detected" || echo "Not a Jetson"
cat /etc/nv_tegra_release
```

### Phase 2: Run the Installer

The installer script handles everything automatically:

```bash
# Modules only
sudo ./install-f2fs.sh

# Modules + format + mount
sudo ./install-f2fs.sh --format /dev/nvme0n1p1 --mount /data

# Custom label and overprovision
sudo ./install-f2fs.sh --format /dev/nvme0n1p1 --mount /data --label mydata --overprovision 2
```

### Options

| Flag | Description | Default |
|---|---|---|
| `--format <device>` | Format the device as F2FS | (none) |
| `--mount <path>` | Mount point (requires `--format`) | (none) |
| `--label <name>` | Volume label | `data` |
| `--overprovision <pct>` | Overprovision % for garbage collector | `1` |
| `-h`, `--help` | Show help | |

### Phase 3: Verify

```bash
lsmod | grep f2fs
cat /proc/crypto | grep -A2 "name.*crc32$"
df -Th /data  # if --mount was used
```

## What the Script Does

1. Installs `f2fs-tools` via apt
2. Detects L4T version from `/etc/nv_tegra_release`
3. Downloads matching kernel source from NVIDIA
4. Builds `crc32_generic.ko` out-of-tree (crypto shash dependency)
5. Builds `f2fs.ko` out-of-tree (core module, without XATTR/ACL)
6. Installs modules to `/lib/modules/$(uname -r)/kernel/`
7. Configures `/etc/modules-load.d/f2fs.conf` for boot persistence
8. Optionally formats the device and updates `/etc/fstab`

## F2FS Mount Options

When `--mount` is used, fstab is configured with:

```
noatime,nodiratime,discard,flush_merge,extent_cache,data_flush
```

| Option | Purpose |
|---|---|
| `noatime` | Skip access time updates — fewer writes |
| `nodiratime` | Same for directories |
| `discard` | TRIM/discard for NVMe SSD health |
| `flush_merge` | Merge concurrent flushes — less overhead |
| `extent_cache` | Cache extent info in memory — faster reads |
| `data_flush` | Flush dirty data before checkpoints — better crash consistency |

## Troubleshooting

| Error | Fix |
|---|---|
| "Cannot load crc32 driver" | `sudo modprobe crc32_generic` |
| "unknown filesystem type 'f2fs'" | `sudo modprobe f2fs` |
| Build fails with acl.c errors | Expected — script builds without XATTR/ACL by design |
| "In use by the system" on mkfs | `sudo fuser -km <mountpoint> && sudo umount -l <mountpoint>` |
| Download URL fails | Check [developer.nvidia.com/embedded/jetson-linux](https://developer.nvidia.com/embedded/jetson-linux) for correct BSP source URL |

## Tested Platforms

- Jetson AGX Orin — JetPack 6 / L4T R36.5.0 / kernel 5.15.185-tegra

Should work on other L4T R36.x releases.

## Prerequisites

- `nvidia-l4t-kernel-headers` (ships with JetPack)
- Internet access (downloads ~220MB kernel source)
- `gcc`, `make` (usually pre-installed)
