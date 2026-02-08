# jetson-f2fs

Build and install F2FS kernel module on NVIDIA Jetson AGX Orin (and other Jetson platforms).

The stock JetPack/L4T kernel ships without F2FS support (`CONFIG_F2FS_FS` and `CONFIG_CRYPTO_CRC32` are not set). This script automates building both modules out-of-tree and optionally formats and mounts an NVMe drive with F2FS.

## Quick start

```bash
git clone https://github.com/long-pham/jetson-f2fs.git
cd jetson-f2fs

# Install modules only
sudo ./install-f2fs.sh

# Install modules + format NVMe + mount at /data
sudo ./install-f2fs.sh --format /dev/nvme0n1p1 --mount /data
```

## Options

| Flag | Description | Default |
|---|---|---|
| `--format <device>` | Format the device as F2FS | (none) |
| `--mount <path>` | Mount point (requires `--format`) | (none) |
| `--label <name>` | Volume label | `data` |
| `--overprovision <pct>` | Overprovision % for garbage collector | `1` |
| `-h`, `--help` | Show help | |

## What it does

1. Installs `f2fs-tools` (mkfs.f2fs)
2. Detects L4T version from `/etc/nv_tegra_release`
3. Downloads the matching L4T kernel source from NVIDIA
4. Builds `crc32_generic.ko` (F2FS dependency missing from stock kernel)
5. Builds `f2fs.ko` (core module, without XATTR/ACL to avoid header conflicts)
6. Installs both modules and configures them to load on boot (`/etc/modules-load.d/f2fs.conf`)
7. Optionally formats a device with F2FS and updates `/etc/fstab`

## Mount options

When using `--mount`, the script configures these optimized fstab options:

| Option | Purpose |
|---|---|
| `noatime` | Skip access time updates — fewer writes |
| `nodiratime` | Same for directories |
| `discard` | TRIM support for NVMe SSD health |
| `flush_merge` | Merge concurrent flushes — less overhead |
| `extent_cache` | Cache extent info — faster reads |
| `data_flush` | Flush dirty data before checkpoints — better crash consistency |

## Tested on

- Jetson AGX Orin — JetPack 6 / L4T R36.5.0 / kernel 5.15.185-tegra

Should work on other L4T R36.x releases.

## Prerequisites

- `nvidia-l4t-kernel-headers` (ships with JetPack by default)
- Internet access (downloads ~220MB kernel source from NVIDIA)
- `gcc` and `make` (usually pre-installed)

## Troubleshooting

| Error | Fix |
|---|---|
| "Cannot load crc32 driver" | `sudo modprobe crc32_generic` |
| "unknown filesystem type 'f2fs'" | `sudo modprobe f2fs` |
| Build fails with acl.c errors | Expected — builds without XATTR/ACL by design |
| "In use by the system" on mkfs | `sudo fuser -km <mountpoint> && sudo umount -l <mountpoint>` |

## Use with LLM agents

This repo is designed to be used by LLM coding agents (Claude Code, Cursor, Copilot, etc.):

- **`CLAUDE.md`** — Project context file. Automatically loaded by Claude Code. Contains quick-start instructions and key context for any LLM agent.
- **`skills/install-f2fs/SKILL.md`** — Claude Code skill definition. Triggers when users ask about F2FS on Jetson.
- **`.claude-plugin/plugin.json`** — Plugin metadata for Claude Code's plugin system.

### Install as a Claude Code plugin

```bash
claude plugin install /path/to/jetson-f2fs
```

### Use directly from any LLM agent

```bash
# 1. Clone the repo
git clone https://github.com/long-pham/jetson-f2fs.git /tmp/jetson-f2fs

# 2. Verify Jetson platform
grep -q tegra /proc/version

# 3. Run the installer
sudo /tmp/jetson-f2fs/install-f2fs.sh --format /dev/nvme0n1p1 --mount /data

# 4. Verify
lsmod | grep f2fs && df -Th /data
```

## Repo structure

```
jetson-f2fs/
├── install-f2fs.sh              # Main installer script
├── CLAUDE.md                    # LLM agent context (auto-loaded by Claude Code)
├── .claude-plugin/
│   └── plugin.json              # Claude Code plugin metadata
├── skills/
│   └── install-f2fs/
│       └── SKILL.md             # Claude Code skill definition
├── README.md
└── LICENSE
```

## License

MIT
