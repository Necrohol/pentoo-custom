#!/bin/bash
# Runs INSIDE the builder container. Driven by environment variables (set by build.sh):
#
#   PENTOO_ARCH   amd64 | arm64 | riscv64            (required)
#   INIT          systemd | openrc                   (default systemd)
#   TOOLCHAIN     llvm | gcc                         (default llvm)
#   TARGETS       space-separated atoms              (default pentoo/pentoo-core)
#   PHASES        any of: sync profile bootstrap world targets shell
#                 (default "sync profile bootstrap world targets")
#   JOBS          make -j                            (default nproc)
#   EJOBS         emerge --jobs                      (default 2)
#   CCACHE        1 to enable ccache (/var/cache/ccache)
#   BINHOST       extra binhost URL (Portage binhost layout, with a Packages index)
#   SANDBOX       off to also disable the ld-preload sandbox
#   PENTOO_CUSTOM_URL / PENTOO_CUSTOM_BRANCH   git source if /src/pentoo-custom is not mounted
#   BOOTSTRAP_PKGS  override the clang bootstrap package list
#
# Volumes expected: /var/cache/binpkgs /var/cache/distfiles /var/log/pentoo-build
# Optional: /src/pentoo-custom (local checkout, preferred over the git URL)
set -euo pipefail

ARCH_DIR="${PENTOO_ARCH:?PENTOO_ARCH (amd64|arm64|riscv64) is required}"
INIT="${INIT:-systemd}"
TOOLCHAIN="${TOOLCHAIN:-llvm}"
TARGETS="${TARGETS:-pentoo/pentoo-core}"
PHASES="${PHASES:-sync profile bootstrap world targets}"
JOBS="${JOBS:-$(nproc)}"
EJOBS="${EJOBS:-2}"
CUSTOM_URL="${PENTOO_CUSTOM_URL:-https://github.com/Necrohol/pentoo-custom.git}"
BOOTSTRAP_PKGS="${BOOTSTRAP_PKGS:-llvm-core/llvm llvm-core/clang llvm-core/lld llvm-runtimes/compiler-rt llvm-runtimes/libcxx llvm-runtimes/libcxxabi llvm-runtimes/libunwind}"

case "$ARCH_DIR" in
  amd64) KW=amd64 ;; arm64) KW=arm64 ;; riscv64) KW=riscv ;;
  *) echo "unknown PENTOO_ARCH=$ARCH_DIR" >&2; exit 2 ;;
esac

LOG_DIR=/var/log/pentoo-build
mkdir -p "$LOG_DIR"
TAG="${ARCH_DIR}-${TOOLCHAIN}-${INIT}"
log() { printf '\n==> %s\n' "$*"; }
run_logged() { # run_logged <logname> cmd...
  local name="$1"; shift
  "$@" 2>&1 | tee "$LOG_DIR/${TAG}.${name}.log"
  return "${PIPESTATUS[0]}"
}
want() { [[ " $PHASES " == *" $1 "* ]]; }

write_repos() {
  mkdir -p /etc/portage/repos.conf /var/db/repos
  cat > /etc/portage/repos.conf/pentoo-build.conf <<EOF
[pentoo]
location = /var/db/repos/pentoo
sync-type = git
sync-uri = https://github.com/pentoo/pentoo-overlay.git
sync-depth = 1
auto-sync = yes

[genpi64]
location = /var/db/repos/genpi64
sync-type = git
sync-uri = https://github.com/GenPi64/genpi64-overlay.git
sync-depth = 1
auto-sync = yes

EOF
  if [[ -d /src/pentoo-custom/profiles ]]; then
    ln -sfn /src/pentoo-custom /var/db/repos/pentoo-custom
    cat >> /etc/portage/repos.conf/pentoo-build.conf <<EOF
[pentoo-custom]
location = /var/db/repos/pentoo-custom
auto-sync = no
EOF
    SYNC_REPOS="pentoo genpi64"
  else
    cat >> /etc/portage/repos.conf/pentoo-build.conf <<EOF
[pentoo-custom]
location = /var/db/repos/pentoo-custom
sync-type = git
sync-uri = ${CUSTOM_URL}
sync-depth = 1
auto-sync = yes
${PENTOO_CUSTOM_BRANCH:+sync-git-clone-extra-opts = --branch ${PENTOO_CUSTOM_BRANCH}}
EOF
    SYNC_REPOS="pentoo genpi64 pentoo-custom"
  fi
}

write_make_conf() {
  local feat="buildpkg -ipc-sandbox -network-sandbox -pid-sandbox"   # rootless-container friendly
  [[ "${SANDBOX:-}" == off ]] && feat+=" -sandbox -usersandbox"
  if [[ "${CCACHE:-0}" == 1 ]]; then
    feat+=" ccache"
    mkdir -p /var/cache/ccache
  fi
  cat >> /etc/portage/make.conf <<EOF

# --- pentoo-custom builder ---
FEATURES="\${FEATURES} ${feat}"
PKGDIR="/var/cache/binpkgs"
DISTDIR="/var/cache/distfiles"
MAKEOPTS="-j${JOBS} -l${JOBS}"
EMERGE_DEFAULT_OPTS="--jobs=${EJOBS} --load-average=${JOBS} --usepkg --binpkg-respect-use=y --keep-going"
CCACHE_DIR="/var/cache/ccache"
EOF
  if [[ -n "${BINHOST:-}" ]]; then
    mkdir -p /etc/portage/binrepos.conf
    printf '[custom-binhost]\npriority = 10\nsync-uri = %s\n' "$BINHOST" > /etc/portage/binrepos.conf/custom.conf
    sed -i 's|^EMERGE_DEFAULT_OPTS="|EMERGE_DEFAULT_OPTS="--getbinpkg |' /etc/portage/make.conf
  fi
  mkdir -p /etc/portage/package.accept_keywords
  # pentoo / pentoo-custom ebuilds are mostly keyworded for amd64 only; see pentoo-custom README
  printf '*/*::pentoo ~%s\n*/*::pentoo-custom ~%s\n' "$KW" "$KW" \
    > /etc/portage/package.accept_keywords/pentoo-repos
}

write_repos
write_make_conf

if want sync; then
  log "sync repos: $SYNC_REPOS"
  run_logged sync emerge --sync $SYNC_REPOS
fi

if want profile; then
  PROFILE_DIR="/var/db/repos/pentoo-custom/profiles/pentoo/hardened/linux/${ARCH_DIR}/23.0/${TOOLCHAIN}/${INIT}"
  if [[ ! -d "$PROFILE_DIR" ]]; then
    echo "profile not found: $PROFILE_DIR" >&2
    echo "available:" >&2
    find /var/db/repos/pentoo-custom/profiles/pentoo/hardened/linux -maxdepth 6 -type d -name "$INIT" >&2 || true
    exit 2
  fi
  log "profile -> $PROFILE_DIR"
  ln -sfn "$PROFILE_DIR" /etc/portage/make.profile
  portageq envvar ARCH ACCEPT_KEYWORDS | sed 's/^/    /'
fi

if want bootstrap && [[ "$TOOLCHAIN" == llvm ]] && ! command -v clang >/dev/null 2>&1; then
  # features/llvm sets CC=clang etc., so clang has to be built with gcc first.
  log "bootstrap clang with gcc: $BOOTSTRAP_PKGS"
  run_logged bootstrap env \
    CC=gcc CXX=g++ LD=ld AR=ar AS=as CPP=cpp NM=nm STRIP=strip RANLIB=ranlib \
    OBJCOPY=objcopy STRINGS=strings OBJDUMP=objdump READELF=readelf ADDR2LINE=addr2line \
    LLVM_USE_LIBCXX= CXXSTDLIB= \
    emerge --oneshot $BOOTSTRAP_PKGS
fi

if want world; then
  log "emerge -uDN @world"
  run_logged world emerge --update --deep --newuse --with-bdeps=y @world || \
    echo "world finished with failures; see $LOG_DIR/${TAG}.world.log" >&2
fi

if want targets; then
  log "emerge $TARGETS"
  run_logged targets emerge --update --deep --newuse $TARGETS || \
    echo "targets finished with failures; see $LOG_DIR/${TAG}.targets.log" >&2
  # what failed / what is still missing as binpkgs
  grep -E '^ \* (Failed|Package:)|!!! |Failed to emerge' "$LOG_DIR/${TAG}.targets.log" \
    > "$LOG_DIR/${TAG}.failures.txt" || true
fi

if want shell; then
  exec /bin/bash -l
fi
log "done: binpkgs in /var/cache/binpkgs, logs in $LOG_DIR/${TAG}.*"
