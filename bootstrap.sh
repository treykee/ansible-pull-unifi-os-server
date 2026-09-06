#!/usr/bin/env bash
# Turn a fresh machine into one managed by ansible-pull.
#
# Run this once, as root, on the host that should run UniFi OS Server:
#
#   curl -fsSL https://raw.githubusercontent.com/treykee/ansible-pull-unifi-os-server/main/bootstrap.sh | sudo bash
#
# or, from a checkout of this repository:
#
#   sudo ./bootstrap.sh
#
# It installs git and ansible-core, clones this repository to the checkout
# directory, and performs the first pull. That first run installs the systemd
# timer which performs every run after it, so this script is not needed again.
set -euo pipefail

REPO_URL="${UOS_PULL_REPO_URL:-https://github.com/treykee/ansible-pull-unifi-os-server.git}"
BRANCH="${UOS_PULL_BRANCH:-main}"
CHECKOUT_DIR="${UOS_PULL_CHECKOUT_DIR:-/var/lib/ansible-pull/unifi-os-server}"

usage() {
  cat <<USAGE
Usage: $0 [--url URL] [--branch REF] [--directory PATH] [--no-run]

  --url URL         Repository to pull from  (default: ${REPO_URL})
  --branch REF      Branch, tag or commit    (default: ${BRANCH})
  --directory PATH  Checkout location        (default: ${CHECKOUT_DIR})
  --no-run          Install prerequisites and clone, but do not pull
  -h, --help        Show this message

The same values can be supplied as the environment variables
UOS_PULL_REPO_URL, UOS_PULL_BRANCH and UOS_PULL_CHECKOUT_DIR.
USAGE
}

RUN_PULL=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) REPO_URL="$2"; shift 2 ;;
    --branch) BRANCH="$2"; shift 2 ;;
    --directory) CHECKOUT_DIR="$2"; shift 2 ;;
    --no-run) RUN_PULL=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

log() { printf '\n== %s\n' "$*"; }

if [[ "$(id -u)" -ne 0 ]]; then
  echo "bootstrap.sh must run as root (it installs packages and a systemd unit)." >&2
  exit 1
fi

# --------------------------------------------------------------------------
# Prerequisites
#
# Only git and ansible-core: everything else this host needs is installed by
# the role, which is the whole point of handing the machine over to a pull.
# --------------------------------------------------------------------------
log "Installing git and ansible-core"
if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y --no-install-recommends git ansible-core
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y git-core ansible-core
elif command -v yum >/dev/null 2>&1; then
  yum install -y git-core ansible-core
else
  echo "No supported package manager found (apt-get, dnf or yum)." >&2
  echo "Install git and ansible-core by hand, then re-run with --no-run." >&2
  exit 1
fi

for bin in git ansible-pull ansible-galaxy; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "'${bin}' is still not on PATH after installing packages." >&2
    exit 1
  fi
done

# --------------------------------------------------------------------------
# Checkout
#
# ansible-pull would clone this itself, but doing it here means the inventory
# file exists before the very first run: ansible-pull silently drops its
# --inventory argument when the path is not present yet.
# --------------------------------------------------------------------------
log "Preparing ${CHECKOUT_DIR}"
mkdir -p "$(dirname "${CHECKOUT_DIR}")"
if [[ -d "${CHECKOUT_DIR}/.git" ]]; then
  git -C "${CHECKOUT_DIR}" remote set-url origin "${REPO_URL}"
  git -C "${CHECKOUT_DIR}" fetch --quiet origin
  git -C "${CHECKOUT_DIR}" checkout --quiet "${BRANCH}"
  echo "updated existing checkout"
else
  git clone --quiet --branch "${BRANCH}" "${REPO_URL}" "${CHECKOUT_DIR}"
  echo "cloned ${REPO_URL} (${BRANCH})"
fi

if [[ "${RUN_PULL}" -eq 0 ]]; then
  log "Done (--no-run): pull with"
  echo "  ansible-pull \\"
  echo "    --url ${REPO_URL} \\"
  echo "    --checkout ${BRANCH} \\"
  echo "    --directory ${CHECKOUT_DIR} \\"
  echo "    --inventory ${CHECKOUT_DIR}/inventory/hosts.yml \\"
  echo "    local.yml"
  exit 0
fi

# --------------------------------------------------------------------------
# First run
#
# This installs the role, the systemd timer that performs every subsequent
# run, and UniFi OS Server itself.
# --------------------------------------------------------------------------
log "Running the first pull"
ansible-pull \
  --url "${REPO_URL}" \
  --checkout "${BRANCH}" \
  --directory "${CHECKOUT_DIR}" \
  --inventory "${CHECKOUT_DIR}/inventory/hosts.yml" \
  local.yml

log "Done"
echo "The timer now owns this host:"
echo "  systemctl list-timers ansible-pull-unifi-os-server.timer"
echo "  journalctl -u ansible-pull-unifi-os-server.service"
