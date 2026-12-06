#!/usr/bin/env bash
set -euo pipefail

# Ensure qlist is available (from app-portage/portage-utils)
if ! command -v qlist &> /dev/null; then
    echo "Error: 'qlist' not found. Emerge app-portage/portage-utils first."
    exit 1
fi

echo "==> 1. Checking active Ruby slot..."
eselect ruby list

echo "==> 2. Rebuilding core Ruby interpreter and virtuals..."
emerge --oneshot --verbose dev-lang/ruby virtual/rubygems virtual/ruby-ssl

echo "==> 3. Rebuilding all installed dev-ruby/* packages..."
RUBY_PKGS=$(qlist -ICS dev-ruby)

if [[ -n "${RUBY_PKGS}" ]]; then
    # shellcheck disable=SC2086
    emerge --oneshot --verbose --keep-going ${RUBY_PKGS}
else
    echo "No dev-ruby/* packages found."
fi

echo "==> 4. Rebuilding any reverse dependencies tied to RUBY_TARGETS..."
emerge --update --deep --newuse --changed-use --with-bdeps=y @world

echo "==> 5. Cleaning up obsolete Ruby slots..."
emerge --depclean --ask
