ARCH="$arch" ./scripts/kconfig/merge_config.sh -m \
    "$OUT_DIR/fragments/00-pentoo-core.cfg" \
    "$platform_defconfig" \
    "$OUT_DIR/fragments/20-pentoo-subsystems.cfg" \
    "$OUT_DIR/fragments/25-arm-riscv-gpus.cfg" \
    "$extra_quirks"

ARCH="$arch" make olddefconfig