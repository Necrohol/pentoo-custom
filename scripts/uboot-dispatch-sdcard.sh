#!/bin/bash
#sys-boot/u-boot

# Example board U-Boot flashing dispatch in your bootstrap script
flash_uboot() {
    local dev="$1" board="$2" blob_dir="/var/cache/uboot-blobs/${board}"
    case "${board}" in
        orangepi-5*|odroid-m2|rockpro64|quartz64)
            # Modern combined Rockchip SPL + FIT image (u-boot-rockchip.bin)
            dd if="${blob_dir}/u-boot-rockchip.bin" of="${dev}" seek=64 conv=notrunc,fsync
            ;;
        pine64*|pinebook-pro)
            # Allwinner sunxi SPL + U-Boot at 8 KiB (sector 16)
            dd if="${blob_dir}/u-boot-sunxi-with-spl.bin" of="${dev}" bs=1024 seek=8 conv=notrunc,fsync
            ;;
        odroid-c4|odroid-c5|odroid-n2*)
            # Amlogic BL1/FIP preserving GPT/MBR partition table
            dd if="${blob_dir}/u-boot.bin.sd.bin" of="${dev}" bs=1 count=442 conv=notrunc,fsync
            dd if="${blob_dir}/u-boot.bin.sd.bin" of="${dev}" bs=512 skip=1 seek=1 conv=notrunc,fsync
            ;;
        orangepi-6*|asahi*)
            # Native UEFI/EDK2 or m1n1 already present; skip raw disk write
            ;;
    esac
}
