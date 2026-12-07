# <repo>/profiles/targets/hybrid-clang/profile.bashrc

_init_gcc_env() {
    # Locate overlay root dynamically from PORTDIR_OVERLAY / repos.conf
    local repo_root=""
    if [[ -n "${PORTAGE_REPO_NAME}" ]]; then
        repo_root="$(portageq get_repo_path "${EROOT:-/}" "${PORTAGE_REPO_NAME}" 2>/dev/null)"
    fi

    if [[ -n "${repo_root}" && -x "${repo_root}/scripts/deploy-gcc_env.sh" ]]; then
        if [[ ! -f "${EROOT:-/}/etc/portage/env/gcc.conf" ]]; then
            einfo "Initializing /etc/portage/env/gcc.conf via deploy-gcc_env.sh..."
            "${repo_root}/scripts/deploy-gcc_env.sh" "${EROOT:-/}"
        fi
    fi
}

# Initialize once during setup phase when emerging onto a fresh stage
if [[ "${EBUILD_PHASE}" == "setup" ]]; then
    _init_gcc_env
fi

# Immediate fallback guard (catches the very first package if gcc.conf was just deployed)
if [[ -f "${EROOT:-/}/etc/portage/package.env/99-gcc-fallback" ]]; then
    if grep -Eq "^${CATEGORY}/${PN}([[:space:]]|$)" "${EROOT:-/}/etc/portage/package.env/99-gcc-fallback"; then
        export CC="${CHOST:+${CHOST}-}gcc"
        export CXX="${CHOST:+${CHOST}-}g++"
        export CPP="${CHOST:+${CHOST}-}gcc -E"
        export AR="${CHOST:+${CHOST}-}ar"
        export NM="${CHOST:+${CHOST}-}nm"
        export RANLIB="${CHOST:+${CHOST}-}ranlib"
        export LDFLAGS="${LDFLAGS//-fuse-ld=lld/-fuse-ld=bfd}"
    fi
fi
