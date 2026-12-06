#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="/srv/chroots"
NSPAWN_DIR="/etc/systemd/nspawn"
MIRROR="https://distfiles.gentoo.org/releases"

mkdir -p "${BASE_DIR}" "${NSPAWN_DIR}"

# Fetch latest stage3 URL from Gentoo autobuild manifests
get_latest_stage3() {
  local arch="$1"
  local variant="$2"
  local manifest_url="${MIRROR}/${arch}/autobuilds/latest-stage3-${variant}.txt"
  local rel_path
  rel_path=$(curl -fsSL "${manifest_url}" | awk '/^[^#]/ {print $1; exit}')
  echo "${MIRROR}/${arch}/autobuilds/${rel_path}"
}

bootstrap_chroot() {
  local name="$1"
  local arch="$2"
  local variant="$3"
  local target="${BASE_DIR}/${name}"

  if [[ -d "${target}/etc/portage" ]]; then
    echo "[*] ${name} already exists at ${target}, skipping unpack."
  else
    mkdir -p "${target}"
    local url
    url=$(get_latest_stage3 "${arch}" "${variant}")
    echo "[+] Downloading ${url}..."
    curl -fL "${url}" | tar -xJp -C "${target}" --xattrs-include='*.*' --numeric-owner
  fi

  # Ensure portage directories exist
  mkdir -p "${target}/etc/portage/env" "${target}/etc/portage/package.use" "${target}/var/db/repos/gentoo" "${target}/var/cache/distfiles"

  # Copy host's generated llvm-core package.use if present
  if [[ -f /etc/portage/package.use/llvm-core ]]; then
    cp /etc/portage/package.use/llvm-core "${target}/etc/portage/package.use/llvm-core"
  fi

  # Write systemd-nspawn unit configuration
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

# 1. Bootstrap chroots (adjust openrc vs systemd variants as needed)
bootstrap_chroot "amd64-hardened"   "amd64" "amd64-llvm-systemd"
bootstrap_chroot "arm64-hardened"   "arm64" "arm64-llvm-systemd"
bootstrap_chroot "riscv64-hardened" "riscv" "rv64_multilib-systemd"

# 2. Configure architecture-specific Hardened & Shadow Stack flags
cat >"${BASE_DIR}/amd64-hardened/etc/portage/make.conf" <<'EOF'
COMMON_FLAGS="-O2 -pipe -march=native -fcf-protection=full"
CFLAGS="${COMMON_FLAGS}"
CXXFLAGS="${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -Wl,-z,shstk -Wl,-z,ibt"
USE="hardened cet pic pie ssp"
EOF

cat >"${BASE_DIR}/arm64-hardened/etc/portage/make.conf" <<'EOF'
COMMON_FLAGS="-O2 -pipe -fsanitize=shadow-call-stack"
CFLAGS="${COMMON_FLAGS}"
CXXFLAGS="${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -fsanitize=shadow-call-stack"
USE="hardened pic pie ssp sanitize"
EOF

cat >"${BASE_DIR}/arm64-hardened/etc/portage/env/gcc.conf" <<'EOF'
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

cat >"${BASE_DIR}/riscv64-hardened/etc/portage/make.conf" <<'EOF'
COMMON_FLAGS="-O2 -pipe -fsanitize=shadow-call-stack"
CFLAGS="${COMMON_FLAGS}"
CXXFLAGS="${COMMON_FLAGS}"
LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,-z,relro -Wl,-z,now -fsanitize=shadow-call-stack"
USE="hardened pic pie ssp sanitize"
EOF

cat >"${BASE_DIR}/riscv64-hardened/etc/portage/env/gcc.conf" <<'EOF'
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

echo "[+] Done. Enter any container via: systemd-nspawn -M arm64-hardened -D /srv/chroots/arm64-hardened"
