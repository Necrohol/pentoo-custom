#!/usr/bin/env bash
set -euo pipefail

# Target root (defaults to /, accepts chroot/sysroot path as $1)
TARGET_ROOT="${1:-/}"
ENV_DIR="${TARGET_ROOT%/}/etc/portage/env"
PKG_ENV_DIR="${TARGET_ROOT%/}/etc/portage/package.env"
PKG_USE_DIR="${TARGET_ROOT%/}/etc/portage/package.use"

# If package.env exists as a regular file, migrate it into a directory
if [[ -f "${PKG_ENV_DIR}" && ! -L "${PKG_ENV_DIR}" ]]; then
    mv "${PKG_ENV_DIR}" "${PKG_ENV_DIR}.bak"
    install -d "${PKG_ENV_DIR}"
    mv "${PKG_ENV_DIR}.bak" "${PKG_ENV_DIR}/00-migrated"
fi

install -d "${ENV_DIR}" "${PKG_ENV_DIR}" "${PKG_USE_DIR}"

# 1. Write standard GNU GCC fallback environment (respects CHOST for crossdev)
cat << 'EOF' > "${ENV_DIR}/gcc.conf"
CC="${CHOST:+${CHOST}-}gcc"
CXX="${CHOST:+${CHOST}-}g++"
CPP="${CHOST:+${CHOST}-}gcc -E"
AR="${CHOST:+${CHOST}-}ar"
NM="${CHOST:+${CHOST}-}nm"
RANLIB="${CHOST:+${CHOST}-}ranlib"
LDFLAGS="${LDFLAGS//-fuse-ld=lld/-fuse-ld=bfd}"
EOF

# 2. Write curated GCC fallback atom list
cat << 'EOF' > "${PKG_ENV_DIR}/99-gcc-fallback"
# Core toolchain & runtime
sys-libs/glibc gcc.conf
sys-devel/gcc gcc.conf
dev-debug/valgrind gcc.conf

# Bootloaders & kernels (unless building kernel with LLVM=1)
sys-boot/grub gcc.conf
sys-kernel/gentoo-kernel gcc.conf
sys-kernel/gentoo-sources gcc.conf

# Languages & math/SIMD libraries (libquadmath / inline asm edge cases)
dev-lang/perl gcc.conf
sci-libs/fftw gcc.conf
media-libs/x264 gcc.conf

# Pentoo / wireless / low-level security tools
net-wireless/aircrack-ng gcc.conf
EOF

# 3. Optional: Disable quadmath on Perl if building Perl with Clang instead of GCC
cat << 'EOF' > "${PKG_USE_DIR}/99-clang-compat"
# Uncomment below if you prefer building dev-lang/perl with Clang instead of gcc.conf
# dev-lang/perl -quadmath
EOF
