# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit git-r3 python-any-r1

DESCRIPTION="TF-A + EDK2 UEFI firmware and Rust UART driver for Raspberry Pi 5 (Project Blueberry)"
HOMEPAGE="https://github.com"
EGIT_REPO_URI="https://github.com"
EGIT_BRANCH="master"
EGIT_SUBMODULES=( "*" )

LICENSE="BSD-2-Clause-Patent BSD"
SLOT="0"
KEYWORDS=""
IUSE="debug +uart-driver"
RDEPEND="dev-embedded/rpi-eeprom"
### users should ensure uefi capabilities via newer rpi Epsom firmware"
BDEPEND="
	${PYTHON_DEPS}
	$(python_gen_any_dep '
		dev-python/pyelftools[${PYTHON_USEDEP}]
		dev-python/setuptools[${PYTHON_USEDEP}]
	')
	sys-apps/dtc
	sys-devel/bc
	sys-power/iasl
	dev-libs/openssl
	sys-apps/util-linux
	!arm64? (
		|| (
			cross-aarch64-linux-gnu/gcc
			(
				llvm-core/llvm[llvm_targets_AArch64]
				llvm-core/clang[llvm_targets_AArch64]
				llvm-core/lld
			)
		)
	)
	uart-driver? (
		dev-util/rustup
	)
"

python_check_deps() {
	python_has_version -b \
		"dev-python/pyelftools[${PYTHON_USEDEP}]" \
		"dev-python/setuptools[${PYTHON_USEDEP}]"
}

pkg_setup() {
	python-any-r1_pkg_setup

	if use uart-driver; then
		export RUSTUP_HOME="${WORKDIR}/rustup"
		export CARGO_HOME="${WORKDIR}/cargo"
	fi
}

src_unpack() {
	git-r3_src_unpack

	if use uart-driver; then
		rustup toolchain install stable --profile minimal --no-self-update \
			|| die "Failed to install stable Rust toolchain via rustup"
		rustup default stable || die
		rustup target add aarch64-unknown-uefi \
			|| die "Failed to add aarch64-unknown-uefi target via rustup"

		pushd "${S}/build-tool" >/dev/null || die
		cargo fetch || die "Failed to fetch Cargo dependencies"
		popd >/dev/null || die
	fi
}

src_prepare() {
	default

	# Fall back to Clang/LLD if neither native arm64 nor cross-aarch64-linux-gnu-gcc is present
	if ! use arm64 && ! type -P aarch64-linux-gnu-gcc >/dev/null; then
		export USE_CLANG_TOOLCHAIN=1
		sed -i \
			-e 's/-t GCC/-t CLANGDWARF/' \
			-e 's/_GCC\/FV/_CLANGDWARF\/FV/' \
			build.sh || die "Failed to patch build.sh for CLANGDWARF"
	fi
}

src_compile() {
	unset CFLAGS CXXFLAGS LDFLAGS

	local debug_flag=0
	use debug && debug_flag=1

	local tfa_flags=()
	if [[ "${USE_CLANG_TOOLCHAIN}" == "1" ]]; then
		export CLANGDWARF_AARCH64_PREFIX="llvm-"
		tfa_flags+=(
			"CC=clang"
			"LD=ld.lld"
		)
	elif ! use arm64 && [[ -z "${CROSS_COMPILE}" ]]; then
		export CROSS_COMPILE="aarch64-linux-gnu-"
	fi

	# 1. Build Rust UEFI UART driver first so EDK2 packs the updated binary into RPI_EFI.fd
	if use uart-driver; then
		local make_target="all"
		use debug && make_target="build"

		emake -C build-tool "${make_target}" \
			|| die "Failed to build uart_hello_driver.efi"

		local edk2_drv_dir="edk2-platforms/Platform/RaspberryPi/RPi5/Drivers/UartHelloDriver"
		if [[ -d "${edk2_drv_dir}" ]]; then
			cp -v build-tool/output/uart_hello_driver.efi "${edk2_drv_dir}/" \
				|| die "Failed to copy updated uart_hello_driver.efi into edk2-platforms"
		fi
	fi

	# 2. Build TF-A + EDK2 UEFI firmware from source (outputs RPI_EFI.fd)
	./build.sh \
		--model 5 \
		--debug "${debug_flag}" \
		--tfa-flags "${tfa_flags[*]}" \
		|| die "UEFI firmware build failed"
}

src_install() {
	insinto "/usr/share/${PN}"
	doins RPI_EFI.fd
	doins config.txt

	if use uart-driver; then
		doins build-tool/output/uart_hello_driver.efi
	fi

	dodoc README.md
}

pkg_postinst() {
	elog "Firmware files installed to ${EROOT}/usr/share/${PN}/"
	elog "Copy RPI_EFI.fd and config.txt to the root of your FAT32 boot partition."
	if use uart-driver; then
		elog "Updated uart_hello_driver.efi built prior to EDK2 packaging (also installed standalone)."
	fi
	elog "Ensure your Raspberry Pi 5 EEPROM is updated to 2025-06-09 or newer to avoid framebuffer issues."
}
