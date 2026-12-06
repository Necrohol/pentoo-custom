#!/usr/bin/env bash
set -euo pipefail

MIRROR="https://distfiles.gentoo.org"
CHROOT_BASE="/srv/chroots"
DOWNLOAD_DIR="${CHROOT_BASE}/_downloads"

# Format: "<arch_directory>:<stage3_variant>"
TARGETS=(
    "amd64:amd64-llvm-openrc"
    "amd64:amd64-llvm-systemd"
    "arm64:arm64-llvm-openrc"
    "arm64:arm64-llvm-systemd"
    "riscv:rv64_multilib-openrc"
    "riscv:rv64_multilib-systemd"
)

# Root privileges are required for --numeric-owner and preserving device nodes/permissions
if [[ "${EUID}" -ne 0 ]]; then
    echo "Error: Run this script as root (sudo) to preserve chroot ownership and permissions." >&2
    exit 1
fi

mkdir -p "${DOWNLOAD_DIR}"
cd "${DOWNLOAD_DIR}"

for target in "${TARGETS[@]}"; do
    ARCH="${target%%:*}"
    VARIANT="${target#*:}"
    BASE_URL="${MIRROR}/releases/${ARCH}/autobuilds"
    POINTER_URL="${BASE_URL}/latest-stage3-${VARIANT}.txt"
    TARGET_DIR="${CHROOT_BASE}/${VARIANT}"

    echo "============================================================"
    echo "Processing ${VARIANT} (${ARCH})..."
    
    # Resolve the relative path to the latest tarball
    REL_PATH=$(curl -fsSL "${POINTER_URL}" | awk '!/^#/ && NF {print $1; exit}')
    if [[ -z "${REL_PATH}" ]]; then
        echo "Error: Could not resolve Stage3 path from ${POINTER_URL}" >&2
        exit 1
    fi

    TARBALL_URL="${BASE_URL}/${REL_PATH}"
    FILENAME=$(basename "${REL_PATH}")

    # Skip download if the verified tarball already exists locally
    if [[ -f "${FILENAME}" && -f "${FILENAME}.sha256" ]] && sha256sum -c "${FILENAME}.sha256" --status; then
        echo "Verified archive ${FILENAME} already exists locally. Skipping download."
    else
        echo "Downloading ${FILENAME} and checksum/signature files..."
        curl -fLO "${TARBALL_URL}"
        curl -fLO "${TARBALL_URL}.sha256"
        curl -fLO "${TARBALL_URL}.asc"

        echo "Verifying SHA256 checksum..."
        sha256sum -c "${FILENAME}.sha256"
    fi

    echo "Unpacking into ${TARGET_DIR}..."
    mkdir -p "${TARGET_DIR}"
    tar xpf "${FILENAME}" --xattrs-include='*.*' --numeric-owner -C "${TARGET_DIR}"

    echo "Done: ${TARGET_DIR}"
done

echo "============================================================"
echo "All 6 Stage3 chroots have been downloaded, verified, and extracted to ${CHROOT_BASE}."
