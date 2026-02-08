# jetson-f2fs

## What this repo does

Builds and installs the F2FS kernel module on NVIDIA Jetson platforms (AGX Orin, etc.) where the stock L4T/JetPack kernel does not include F2FS support.

## Quick start for LLM agents

```bash
# 1. Verify this is a Jetson device
grep -q tegra /proc/version || echo "ERROR: Not a Jetson platform"

# 2. Install F2FS modules only
sudo ./install-f2fs.sh

# 3. Or install + format NVMe + mount
sudo ./install-f2fs.sh --format /dev/nvme0n1p1 --mount /data
```

## Key files

- `install-f2fs.sh` — Main installer script. Run with sudo. Accepts `--format`, `--mount`, `--label`, `--overprovision` flags.
- `skills/install-f2fs/SKILL.md` — Claude Code skill definition with full documentation.
- `.claude-plugin/plugin.json` — Claude Code plugin metadata.

## Important context

- The stock Tegra kernel is missing `CONFIG_F2FS_FS` and `CONFIG_CRYPTO_CRC32`.
- The script builds TWO modules out-of-tree: `crc32_generic.ko` (crypto dependency) and `f2fs.ko`.
- F2FS is built WITHOUT XATTR/ACL support to avoid kernel header conflicts. This is intentional and safe for standard use.
- The script auto-detects the L4T version and downloads the correct kernel source from NVIDIA.
- Formatting a device is DESTRUCTIVE — always confirm with the user before using `--format`.
