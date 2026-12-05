#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="${1:-/usr/src/linux}"
OUT_DIR="${2:-/etc/portage/savedconfig/sys-kernel/pentoo-matrix}"
PENTOO_CFG=$(ls /usr/share/pentoo-sources/config-amd64-* | sort -V | tail -n1)

mkdir -p "$OUT_DIR/fragments"
cd "$KERNEL_DIR"

# --- STEP 1: Slice Pentoo amd64 into reusable fragments ---
cp "$PENTOO_CFG" .config
make ARCH=x86_64 savedefconfig

# Keep AMDGPU/NOUVEAU for ARM64 PCIe servers/SBCs; drop pure x86/Intel-GPU silicon
grep -vE '^CONFIG_(X86|ISA|EISA|MCA|AGP|DRM_I915|DRM_XE|INTEL_IDLE|INTEL_PSTATE|MICROCODE|HYPERV|XEN_PV)' \
    defconfig > "$OUT_DIR/fragments/00-pentoo-core.cfg"

# Extract locked-in subsystems from full Pentoo config
grep -E '^CONFIG_(GENTOO|NVME|BLK_DEV_NVME|FS_|EXT4|BTRFS|XFS|F2FS|ZFS|SQUASHFS|OVERLAY_FS|FUSE|CIFS|NFS|ISO9660|UDF|VFAT|EXFAT|NTFS|MEDIA_|VIDEO_|V4L|DVB_|USB_VIDEO|UVC|DRM_AMDGPU|DRM_NOUVEAU)' \
    "$PENTOO_CFG" > "$OUT_DIR/fragments/20-pentoo-subsystems.cfg"

# --- STEP 2: Build target configs via merge_config.sh ---
build_target() {
    local target_name="$1"
    local arch="$2"
    local platform_defconfig="$3"
    local extra_quirks="${4:-}"

    echo "=== Building config for: $target_name ($arch) ==="
    local args=(
        "$OUT_DIR/fragments/00-pentoo-core.cfg"
        "$platform_defconfig"
        "$OUT_DIR/fragments/20-pentoo-subsystems.cfg"
    )
    [[ -n "$extra_quirks" && -f "$extra_quirks" ]] && args+=("$extra_quirks")

    ARCH="$arch" ./scripts/kconfig/merge_config.sh -m "${args[@]}"
    ARCH="$arch" make olddefconfig
    cp .config "$OUT_DIR/${target_name}.config"
}

# Examples (adjust defconfig paths to match your patched tree/fragments):
build_target "arm64-ampere-server" "arm64" "arch/arm64/configs/defconfig" "$OUT_DIR/fragments/30-arm64-server.cfg"
build_target "arm64-orangepi"      "arm64" "arch/arm64/configs/defconfig" "$OUT_DIR/fragments/30-arm64-rockchip.cfg"
build_target "arm64-asahi"         "arm64" "arch/arm64/configs/defconfig" "$OUT_DIR/fragments/30-arm64-asahi.cfg"
build_target "riscv64-embedded"    "riscv" "arch/riscv/configs/defconfig" "$OUT_DIR/fragments/30-riscv-embedded.cfg"
