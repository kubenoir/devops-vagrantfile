#!/bin/bash
# Install the current DNSSEC root trust anchors for systemd-resolved.
#
# The systemd version in older boxes knows only the root key from 2017, so with
# DNSSEC enabled no name can be resolved since the root key rollover.
# Source: https://data.iana.org/root-anchors/root-anchors.xml
set -euo pipefail

anchor_file=/etc/dnssec-trust-anchors.d/root.positive

# Nothing to do without systemd-resolved, or if it does not validate DNSSEC
dnssec_state=$(resolvectl dnssec 2>/dev/null || true)
if ! grep -qE ': (yes|allow-downgrade)$' <<<"$dnssec_state" || [ -e "$anchor_file" ]; then
    exit 0
fi

echo "Installing the current DNSSEC root trust anchors"
mkdir -p "$(dirname "$anchor_file")"
cat >"$anchor_file" <<'ANCHORS'
. IN DS 20326 8 2 E06D44B80B8F1D39A95C0B0D7C65D08458E880409BBC683457104237C7F8EC8D
. IN DS 38696 8 2 683D2D0ACB8C9B712A1948B27F741219298D0A450D612C483AF444A4C0FB2B16
ANCHORS
chmod 0644 "$anchor_file"
systemctl restart systemd-resolved
