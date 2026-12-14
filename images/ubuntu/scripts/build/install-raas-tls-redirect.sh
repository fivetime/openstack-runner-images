#!/bin/bash -e
################################################################################
##  File:  install-raas-tls-redirect.sh
##  Desc:  Install tls-redirect (RaaS only): it sends the traffic of configured
##         hosts through an in-datacenter entry.
##         Installing it changes nothing: without /etc/tls-redirect/config.json
##         the unit does not start. The image must not carry a configuration,
##         an address or a CA; the orchestrator delivers them at boot.
################################################################################

DEB="${TLS_REDIRECT_DEB:?TLS_REDIRECT_DEB is required}"
echo "${TLS_REDIRECT_SHA256:?TLS_REDIRECT_SHA256 is required}  ${DEB}" | sha256sum -c -
apt-get install -y --no-install-recommends "${DEB}"
rm -f "${DEB}"

# Fail the build, not the first job.
tls-redirect --version
command -v nft
test ! -e /etc/tls-redirect/config.json
test "$(systemctl is-enabled tls-redirect || true)" = disabled
test "$(systemctl is-active tls-redirect || true)" = inactive
! grep -q tls-redirect /etc/environment || exit 1
test ! -e /usr/local/share/ca-certificates/tls-redirect.crt
