EAPI=8

DESCRIPTION="Install Git-backed Portage repos.conf and postsync hook for gentoo"
HOMEPAGE="https://wiki.gentoo.org/wiki/Portage_with_Git" 
### Automation of this tedious process at scale ⚖️  so you don't have to 
SRC_URI=""

LICENSE="MIT"
SLOT="0"
KEYWORDS="~*"

RDEPEND="dev-vcs/git"
BDEPEND="${RDEPEND}"
## ensures git is installed before continuing...

S="${WORKDIR}"

src_install() {
	insinto /etc/portage/repos.conf
	newins - gentoo.conf <<EOF
[DEFAULT]
auto-sync = yes
main-repo = gentoo
strict-misc-digests = true
sync-allow-hardlinks = true
sync-openpgp-key-refresh = true
sync-rcu = false

[gentoo]
auto-sync = yes
location = /var/db/repos/gentoo
masters = 
priority = -1000
strict-misc-digests = true
sync-allow-hardlinks = true
sync-openpgp-key-path = /usr/share/openpgp-keys/gentoo-release.asc
sync-openpgp-key-refresh = true
sync-openpgp-key-refresh-retry-count = 40
sync-openpgp-key-refresh-retry-delay-exp-base = 2
sync-openpgp-key-refresh-retry-delay-max = 60
sync-openpgp-key-refresh-retry-delay-mult = 4
sync-openpgp-key-refresh-retry-overall-timeout = 1200
sync-openpgp-keyserver = hkps://keys.gentoo.org
sync-rcu = false
sync-type = git
sync-uri = https://github.com/gentoo-mirror/gentoo.git
#PRIMARY_URI="https://github.com/gentoo-mirror/gentoo.git"
#MIRROR_URI="https://codeberg.org/gentoo/gentoo.git"
#UPSTREAM_URI="https://anongit.gentoo.org/git/repo/sync/gentoo.git"
EOF

#### 👽🦯 probes mirror speed of github.com,  gentoo.org , codeberg.org 
### adds all mirrors to get remotes in .git of gentoo,   best times ⏱️ wins 🏆 
# via curl in Milliseconds.. picks faster mirror of the moment... 
	exeinto /etc/portage/repo.postsync.d
	newexe "${T}/50-git-remotes" 50-git-remotes
	fperms 0755 /etc/portage/repo.postsync.d/50-git-remotes

}

pkg_postinst() {
	local repo_dir="${EROOT}/var/db/repos/gentoo"

	# Only wipe if it exists and is NOT already a git repo
	if [[ -d "${repo_dir}" && ! -d "${repo_dir}/.git" ]]; then
		ewarn "Removing legacy non-git repository at ${repo_dir}..."
		rm -rf "${repo_dir}" || die "Failed to remove ${repo_dir}"
	fi

	if [[ ! -d "${repo_dir}/.git" ]]; then
		elog "Portage is now configured to sync ::gentoo via shallow Git."
		elog "Run 'emaint sync -r gentoo' after emerge finishes to populate the tree."
	ewarn "Review /etc/portage/repos.conf/gentoo.conf and verify your profile with:\
	eselect profile list & ,eselect profile set , \
	as conversion can possibly break profile symlinks"
	fi
}

