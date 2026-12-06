# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit git-r3 go-module

DESCRIPTION="Tyde: Material-design Linux/Unix desktop environment built with Fyne (FyshOS)"
HOMEPAGE="https://github.com/FyshOS/tyde https://fyshos.com"
EGIT_REPO_URI="https://github.com/FyshOS/tyde.git"
EGIT_BRANCH="develop"

LICENSE="BSD"
SLOT="0"
# Live ebuild: no keywords
PROPERTIES="live"
# Live ebuild fetches Go modules at build time.
# For a versioned ebuild, ship a vendor tarball (go mod vendor) in SRC_URI instead.
RESTRICT="network-sandbox"

IUSE="+arandr +connman connman-ui networkmanager +brightnessctl xbacklight"
REQUIRED_USE="
	?? ( brightnessctl xbacklight )
	?? ( connman networkmanager )
	connman-ui? ( !networkmanager )
"

# Tyde shells out to these helpers for settings; none are build-time deps.
# Brightness: brightnessctl OR xbacklight (mutually exclusive here).
RDEPEND="
	virtual/opengl
	x11-libs/libX11
	x11-libs/libXcursor
	x11-libs/libXi
	x11-libs/libXinerama
	x11-libs/libXrandr
	x11-libs/libXxf86vm
	x11-libs/libXcomposite
	arandr? ( x11-misc/arandr )
	connman? ( net-misc/connman-gtk )
	connman-ui? ( net-misc/connman-ui )
	networkmanager? (
		net-misc/networkmanager
		gnome-extra/nm-applet
	)
	brightnessctl? ( sys-power/brightnessctl )
	xbacklight? ( x11-apps/xbacklight )
"
DEPEND="
	virtual/opengl
	x11-libs/libX11
	x11-libs/libXcursor
	x11-libs/libXi
	x11-libs/libXinerama
	x11-libs/libXrandr
	x11-libs/libXxf86vm
	x11-libs/libXcomposite
"
BDEPEND="
	>=dev-lang/go-1.21
	virtual/pkgconfig
"
PDEPEND="x11-wm/tyde-runner"

src_unpack() {
	git-r3_src_unpack
	pushd "${S}" >/dev/null || die
	ego mod download
	popd >/dev/null || die
}

src_compile() {
	# Upstream flow: `make` then `sudo make install`.
	# Verify the Makefile honours DESTDIR/PREFIX; patch if not.
	emake
}

src_install() {
	emake DESTDIR="${D}" PREFIX="${EPREFIX}/usr" install
	einstalldocs
}

pkg_postinst() {
	elog "Tyde should now appear as a session in your display manager."
	elog "Optional: x11-wm/tyde-runner for a more resilient session on pre-release builds,"
	elog "and Fin (github.com/fyshos/fin) as a matching display manager."
}
