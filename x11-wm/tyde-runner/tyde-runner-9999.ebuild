# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit git-r3 go-module

DESCRIPTION="Resilient runner for the Tyde desktop: restarts Tyde after a crash"
HOMEPAGE="https://github.com/FyshOS/tyde https://fyshos.com"
EGIT_REPO_URI="https://github.com/FyshOS/tyde.git"
EGIT_BRANCH="develop"

LICENSE="BSD"
SLOT="0"
PROPERTIES="live"
RESTRICT="network-sandbox"

RDEPEND="x11-wm/tyde-desktop"
BDEPEND=">=dev-lang/go-1.21"

src_unpack() {
	git-r3_src_unpack
	pushd "${S}" >/dev/null || die
	ego mod download
	popd >/dev/null || die
}

src_compile() {
	# Upstream: go install fyshos.com/tyde/cmd/tyde_runner@develop
	ego build -o tyde_runner ./cmd/tyde_runner
}

src_install() {
	dobin tyde_runner
	einstalldocs
}

pkg_postinst() {
	elog "Run tyde_runner instead of tyde in your session for a more resilient"
	elog "desktop when testing pre-release builds."
}
