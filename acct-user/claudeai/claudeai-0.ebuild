# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit acct-user

DESCRIPTION="User for the local Claude agent (home: /home/claudeai)"

KEYWORDS="~amd64 ~arm64 ~riscv"

# -1: dynamic UID (the policy value for overlays)
ACCT_USER_ID=-1
ACCT_USER_COMMENT="Local Claude agent"
# a real shell: Claude Code runs its tools through bash
ACCT_USER_SHELL=/bin/bash
ACCT_USER_HOME=/home/claudeai
ACCT_USER_HOME_OWNER=claudeai:claudeai
ACCT_USER_HOME_PERMS=0750
ACCT_USER_GROUPS=( claudeai )

acct-user_add_deps
