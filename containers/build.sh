#!/usr/bin/env bash
# Host-side driver: build pentoo-custom targets for amd64 / arm64 / riscv64 in containers.
# Works with rootless podman, podman-docker (docker -> podman shim) or docker.
#
#   containers/build.sh                                   # all arches x systemd+openrc, pentoo-core
#   containers/build.sh -a arm64 -i systemd               # one combination
#   containers/build.sh -a amd64 -i systemd -p shell      # drop into a shell in that builder
#   containers/build.sh -a arm64,riscv64 -t "pentoo/pentoo-core pentoo/pentoo-base"
#
# Options
#   -a ARCHES   comma list (default amd64,arm64,riscv64)
#   -i INITS    comma list (default systemd,openrc)
#   -T TOOLCH   llvm | gcc (default llvm)
#   -t TARGETS  emerge atoms, quoted (default pentoo/pentoo-core)
#   -p PHASES   sync profile bootstrap world targets shell (default: all but shell)
#   -s DIR      local pentoo-custom checkout to use (default: this repo)
#   -l DIR      log directory (default ./build-logs)
#   -c          enable ccache
#   -n          rebuild builder image without cache
#
# Env: ENGINE=podman|docker  STAGE3_TAG=<tag>  BINHOST=<url>  JOBS=<n>  EJOBS=<n>  RUN_EXTRA="<podman run args>"
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
ARCHES=amd64,arm64,riscv64 INITS=systemd,openrc TOOLCHAIN=llvm
TARGETS="pentoo/pentoo-core" PHASES="" SRC="$REPO" LOGS="$PWD/build-logs" CCACHE=0 NOCACHE=""

while getopts "a:i:T:t:p:s:l:cn" o; do
  case $o in
    a) ARCHES=$OPTARG ;; i) INITS=$OPTARG ;; T) TOOLCHAIN=$OPTARG ;; t) TARGETS=$OPTARG ;;
    p) PHASES=$OPTARG ;; s) SRC=$(realpath "$OPTARG") ;; l) LOGS=$(realpath -m "$OPTARG") ;;
    c) CCACHE=1 ;; n) NOCACHE="--no-cache" ;;
    *) sed -n '2,22p' "$0"; exit 1 ;;
  esac
done

ENGINE="${ENGINE:-$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)}"
command -v "$ENGINE" >/dev/null || { echo "need podman or docker" >&2; exit 1; }
HOST_ARCH="$(uname -m)"; case "$HOST_ARCH" in x86_64) HOST_ARCH=amd64 ;; aarch64) HOST_ARCH=arm64 ;; riscv64) ;; esac

declare -A PLATFORM=( [amd64]=linux/amd64 [arm64]=linux/arm64 [riscv64]=linux/riscv64 )
declare -A QEMU=( [arm64]=qemu-aarch64 [riscv64]=qemu-riscv64 [amd64]=qemu-x86_64 )
declare -A STAGE_ARCH=( [amd64]=amd64 [arm64]=arm64 [riscv64]=rv64_lp64d )   # riscv tag: verify on Docker Hub

mkdir -p "$LOGS"
for arch in ${ARCHES//,/ }; do
  [[ -n "${PLATFORM[$arch]:-}" ]] || { echo "unknown arch $arch" >&2; exit 1; }
  if [[ "$arch" != "$HOST_ARCH" && ! -e "/proc/sys/fs/binfmt_misc/${QEMU[$arch]}" ]]; then
    cat >&2 <<EOF
$arch is foreign to this host ($HOST_ARCH) and no qemu binfmt handler is registered.
One-time, as root (rootless podman then uses it):
    podman run --rm --privileged docker.io/multiarch/qemu-user-static --reset -p yes
(or install your distro's qemu-user-static + binfmt package)
EOF
    exit 1
  fi
  for init in ${INITS//,/ }; do
    tag="${STAGE3_TAG:-${STAGE_ARCH[$arch]}-$init}"
    img="pentoo-build:${arch}-${init}"
    echo "### $arch / $TOOLCHAIN / $init   (stage3 $tag)"
    "$ENGINE" build $NOCACHE --platform "${PLATFORM[$arch]}" \
      --build-arg "STAGE3=docker.io/gentoo/stage3:${tag}" \
      -t "$img" -f "$HERE/Containerfile" "$HERE"

    phases="${PHASES:-sync profile bootstrap world targets}"
    tty=(); [[ "$phases" == *shell* ]] && tty=(-it)
    # shellcheck disable=SC2086
    "$ENGINE" run --rm ${tty[@]+"${tty[@]}"} --platform "${PLATFORM[$arch]}" \
      -v "pentoo-binpkgs-${arch}-${TOOLCHAIN}-${init}:/var/cache/binpkgs" \
      -v "pentoo-distfiles:/var/cache/distfiles" \
      -v "pentoo-ccache-${arch}:/var/cache/ccache" \
      -v "$SRC:/src/pentoo-custom:ro,z" \
      -v "$LOGS:/var/log/pentoo-build:z" \
      -e PENTOO_ARCH="$arch" -e INIT="$init" -e TOOLCHAIN="$TOOLCHAIN" \
      -e TARGETS="$TARGETS" -e PHASES="$phases" -e CCACHE="$CCACHE" \
      -e JOBS="${JOBS:-$(nproc)}" -e EJOBS="${EJOBS:-2}" -e BINHOST="${BINHOST:-}" \
      ${RUN_EXTRA:-} "$img"
  done
done
