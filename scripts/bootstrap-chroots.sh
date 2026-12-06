#!/usr/bin/env bash
# scripts/bootstrap-chroots.sh
# Download + verify the latest Gentoo stage3 (LLVM, openrc and systemd) for
# amd64, arm64 and riscv64, unpack each into /srv/chroots/<variant>,
# apply per-arch hardening flags, and write systemd-nspawn configs.
#
# Usage: sudo ./scripts/bootstrap-chroots.sh [variant ...]
#   No args = all six. Example: sudo ./gentoo-chroots.sh arm64-llvm-systemd
set -euo pipefail

MIRROR="${MIRROR:-https://distfiles.gentoo.org}"
CHROOT_BASE="${CHROOT_BASE:-/srv/chroots}"
DOWNLOAD_DIR="${CHROOT_BASE}/_downloads"
NSPAWN_DIR="/etc/systemd/nspawn"
HARDEN_MARKER="# --- gentoo-chroots.sh hardening ---"

# "<arch_directory>:<stage3_variant>"
TARGETS=(
  "amd64:amd64-llvm-openrc"
  "amd64:amd64-llvm-systemd"
  "arm64:arm64-llvm-openrc"
  "arm64:arm64-llvm-systemd"
  "riscv:rv64_multilib-openrc"
  "riscv:rv64_multilib-systemd"
)

if [[ "${EUID}" -ne 0 ]]; then
  echo "Error: run as root (needed for --numeric-owner, device nodes, /etc/systemd/nspawn)." >&2
  exit 1
fi

mkdir -p "${CHROOT_BASE}" "${DOWNLOAD_DIR}" "${NSPAWN_DIR}"

# ---------------------------------------------------------------- helpers
resolve_stage3_path() {
  # latest-stage3-*.txt is PGP clearsigned; pick the first line that is a tarball path.
  local url="$1"
  curl -fsSL "${url}" | awk '$1 ~ /\.tar\.(xz|zst)$/ {print $1; exit}'
}

fetch_and_verify() {
  local tarball_url="$1" filename="$2"

  if [[ -f "${filename}" && -f "${filename}.sha256" ]] && verify_sha256 "${filename}"; then
    echo "    Verified ${filename} already present; skipping download."
    return 0
  fi

  echo "    Downloading ${filename} (+ .sha256, .asc)..."
  curl -fLO "${tarball_url}"
  curl -fLO "${tarball_url}.sha256"
  curl -fLO "${tarball_url}.asc" || echo "    (no .asc available)"

  verify_sha256 "${filename}" || { echo "Error: SHA256 mismatch for ${filename}" >&2; exit 1; }

  # Optional GPG check (requires Gentoo release keys in your keyring)
  if command -v gpg >/dev/null && [[ -f "${filename}.asc" ]]; then
    if gpg --verify "${filename}.asc" "${filename}" 2>/dev/null; then
      echo "    GPG signature OK."
    else
      echo "    WARNING: GPG verify failed/skipped (import Gentoo release keys to enforce)." >&2
    fi
  fi
}

verify_sha256() {
  # .sha256 may contain comments/signature armor; grab the line for our file.
  local f="$1" expected actual
  expected=$(awk -v f="${f}" '$2 == f && $1 ~ /^[0-9a-f]{64}$/ {print $1; exit}' "${f}.sha256")
  [[ -z "${expected}" ]] && expected=$(awk '$1 ~ /^[0-9a-f]{64}$/ {print $1; exit}' "${f}.sha256")
  [[ -z "${expected}" ]] && return 1
  actual=$(sha256sum "${f}" | awk '{print $1}')
  [[ "${expected}" == "${actual}" ]]
}

apply_hardening() {
  local arch="$1" target="$2"
  local pc="${target}/etc/portage"
  mkdir -p "${pc}/env" "${pc}/package.use"

  # Append (don't clobber) so the stage3's MAKEOPTS/etc. survive. Idempotent via marker.
  [[ -f "${pc}/make.conf" ]] || touch "${pc}/make.conf"
  if grep -qF "${HARDEN_MARKER}" "${pc}/make.conf"; then
    echo "    Hardening already applied to make.conf."
  else
    case "${arch}" in
      amd64)
        cat >>"${pc}/make.conf" <<EOF

${HARDEN_MARKER}
COMMON_FLAGS="-O2 -pipe -march=native -fcf-protection=full"
CFLAGS="\${COMMON_FLAGS}"
CXXFLAGS="\${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -Wl,-z,shstk -Wl,-z,ibt"
USE="\${USE} hardened cet pic pie ssp"
EOF
        ;;
      arm64)
        cat >>"${pc}/make.conf" <<EOF

${HARDEN_MARKER}
COMMON_FLAGS="-O2 -pipe -fsanitize=shadow-call-stack"
CFLAGS="\${COMMON_FLAGS}"
CXXFLAGS="\${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -fsanitize=shadow-call-stack"
USE="\${USE} hardened pic pie ssp sanitize"
EOF
        cat >"${pc}/env/gcc.conf" <<'EOF'
CC="aarch64-unknown-linux-gnu-gcc"
CXX="aarch64-unknown-linux-gnu-g++"
AR="aarch64-unknown-linux-gnu-ar"
NM="aarch64-unknown-linux-gnu-nm"
RANLIB="aarch64-unknown-linux-gnu-ranlib"
LD="aarch64-unknown-linux-gnu-ld.bfd"
CFLAGS="${CFLAGS/-fsanitize=shadow-call-stack/-ffixed-x18}"
CXXFLAGS="${CXXFLAGS/-fsanitize=shadow-call-stack/-ffixed-x18}"
LDFLAGS="${LDFLAGS/-fsanitize=shadow-call-stack/} -fuse-ld=bfd"
EOF
        ;;
      riscv)
        cat >>"${pc}/make.conf" <<EOF

${HARDEN_MARKER}
COMMON_FLAGS="-O2 -pipe -fsanitize=shadow-call-stack"
CFLAGS="\${COMMON_FLAGS}"
CXXFLAGS="\${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -fsanitize=shadow-call-stack"
USE="\${USE} hardened pic pie ssp sanitize"
EOF
        cat >"${pc}/env/gcc.conf" <<'EOF'
CC="riscv64-unknown-linux-gnu-gcc"
CXX="riscv64-unknown-linux-gnu-g++"
AR="riscv64-unknown-linux-gnu-ar"
NM="riscv64-unknown-linux-gnu-nm"
RANLIB="riscv64-unknown-linux-gnu-ranlib"
LD="riscv64-unknown-linux-gnu-ld.bfd"
CFLAGS="${CFLAGS/-fsanitize=shadow-call-stack/-ffixed-x3}"
CXXFLAGS="${CXXFLAGS/-fsanitize=shadow-call-stack/-ffixed-x3}"
LDFLAGS="${LDFLAGS/-fsanitize=shadow-call-stack/} -fuse-ld=bfd"
EOF
        ;;
    esac
    echo "    Hardening flags applied (${arch})."
  fi

  # Copy host's llvm-core package.use if present
  if [[ -f /etc/portage/package.use/llvm-core ]]; then
    cp /etc/portage/package.use/llvm-core "${pc}/package.use/llvm-core"
  fi
}

write_nspawn() {
  local name="$1" target="$2"
  mkdir -p "${target}/var/db/repos/gentoo" "${target}/var/cache/distfiles"
  cat >"${NSPAWN_DIR}/${name}.nspawn" <<EOF
[Exec]
Boot=no
Environment=TERM=xterm-256color

[Files]
BindReadOnly=/var/db/repos/gentoo
Bind=/var/cache/distfiles

[Network]
VirtualEthernet=no
EOF
}

# ------------------------------------------------------------------- main
cd "${DOWNLOAD_DIR}"
WANTED=("$@")

for entry in "${TARGETS[@]}"; do
  ARCH="${entry%%:*}"
  VARIANT="${entry#*:}"

  if [[ ${#WANTED[@]} -gt 0 ]]; then
    match=0
    for w in "${WANTED[@]}"; do [[ "${w}" == "${VARIANT}" ]] && match=1; done
    [[ ${match} -eq 1 ]] || continue
  fi

  BASE_URL="${MIRROR}/releases/${ARCH}/autobuilds"
  TARGET_DIR="${CHROOT_BASE}/${VARIANT}"

  echo "============================================================"
  echo "[*] ${VARIANT} (${ARCH})"

  if [[ -d "${TARGET_DIR}/etc/portage" ]]; then
    echo "    Already unpacked at ${TARGET_DIR}; skipping download/unpack."
  else
    REL_PATH=$(resolve_stage3_path "${BASE_URL}/latest-stage3-${VARIANT}.txt")
    if [[ -z "${REL_PATH}" ]]; then
      echo "Error: could not resolve stage3 path for ${VARIANT}" >&2
      exit 1
    fi
    FILENAME=$(basename "${REL_PATH}")
    fetch_and_verify "${BASE_URL}/${REL_PATH}" "${FILENAME}"

    echo "    Unpacking into ${TARGET_DIR}..."
    mkdir -p "${TARGET_DIR}"
    tar xpf "${FILENAME}" --xattrs-include='*.*' --numeric-owner -C "${TARGET_DIR}"
  fi

  apply_hardening "${ARCH}" "${TARGET_DIR}"
  write_nspawn "${VARIANT}" "${TARGET_DIR}"
  echo "    Done: ${TARGET_DIR}"
done

echo "============================================================"
echo "[+] Finished. Enter a container with:"
echo "    systemd-nspawn -M <variant> -D ${CHROOT_BASE}/<variant>"
echo "    (arm64/riscv64 on an amd64 host need qemu-user + binfmt_misc registered)"
