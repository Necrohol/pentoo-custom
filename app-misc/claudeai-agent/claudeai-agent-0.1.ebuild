# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit systemd

DESCRIPTION="Local Claude Code agent as a service (tmux session) under the claudeai user"
HOMEPAGE="https://github.com/Necrohol/pentoo-custom"

S="${WORKDIR}"

# only covers the files in this package; Claude Code itself is dev-util/claude-code
LICENSE="GPL-2"
SLOT="0"
# dev-util/claude-code ships amd64 and arm64 binaries only (no riscv64)
KEYWORDS="~amd64 ~arm64"
IUSE="sudo"

RDEPEND="
	acct-group/claudeai
	acct-user/claudeai
	app-misc/jq
	app-misc/tmux
	dev-util/claude-code
	dev-vcs/git
	net-misc/curl
	sys-apps/util-linux
	sudo? ( app-admin/sudo )
"

src_install() {
	dobin "${FILESDIR}/claudeai" \
		"${FILESDIR}/claudeai-forgejo" \
		"${FILESDIR}/claudeai-forgejo-mcp" \
		"${FILESDIR}/claudeai-git-credential"

	systemd_dounit "${FILESDIR}/claudeai-agent.service"

	newinitd "${FILESDIR}/claudeai-agent.initd" claudeai-agent
	newconfd "${FILESDIR}/claudeai-agent.confd" claudeai-agent
}

pkg_postinst() {
	elog "The agent runs Claude Code in a tmux session as user 'claudeai' (/home/claudeai)."
	elog "Work happens in /home/claudeai/workspace."
	elog
	elog "First start (log in once; Claude Code needs a paid subscription):"
	elog "  systemd: systemctl enable --now claudeai-agent"
	elog "  openrc:  rc-update add claudeai-agent default && rc-service claudeai-agent start"
	elog "  then:    claudeai attach     (complete the login inside the session; detach with C-b d)"
	elog
	elog "Other commands: claudeai status | shell | run \"<prompt>\""
	elog "Run as root, or as a user allowed by sudo to run commands as claudeai (USE=sudo)."
	elog
	elog "Forgejo instead of GitHub: create a dedicated Forgejo user for the agent and a scoped"
	elog "access token for it (Settings > Applications; read:user, write:repository, write:issue),"
	elog "then run: claudeai forgejo setup   (stores the token 0600 under /home/claudeai/.config/claudeai,"
	elog "sets a git credential helper, and registers the forgejo-mcp server with Claude Code)."
	elog "raohwork/forgejo-mcp is not packaged here (install it from your overlay); it must be on PATH"
	elog "for the claudeai user as 'forgejo-mcp'."
	elog "Mirror a repository into Forgejo with: claudeai forgejo mirror https://github.com/owner/repo"
	elog
	elog "Run dispatch-conf/etc-update after installing dev-util/claude-code so that"
	elog "/etc/claude-code/managed-settings.json is merged; otherwise claude may install"
	elog "itself into /home/claudeai on first run."
	elog
	elog "systemd hardening is deliberately light (NoNewPrivileges, PrivateTmp, ProtectSystem=full)."
	elog "Tighten or loosen it with a drop-in: systemctl edit claudeai-agent"
}
