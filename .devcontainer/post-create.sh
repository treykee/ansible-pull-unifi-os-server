#!/usr/bin/env bash
# Prepare the container for working on this ansible-pull repository.
#
# There is nothing to link onto the roles path here, unlike the role
# repositories: this repo's playbook fetches the role it manages from
# requirements.yml, exactly the way a pulled host does. Installing it the same
# way in the devcontainer means the checkout you edit resolves like the one on
# a managed machine, rather than against a symlink that only exists locally.
set -euo pipefail

WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${WORKSPACE}"

# The role in requirements.yml is fetched with git, so the container needs the
# host's SSH identity before anything tries to clone.
bash "${WORKSPACE}/.devcontainer/ssh-from-host.sh"

if [[ -f venv/requirements.txt ]]; then
  python3 -m pip install --quiet --upgrade pip
  python3 -m pip install --quiet -r venv/requirements.txt
fi

if [[ -f requirements.yml ]]; then
  # Same flags local.yml uses, into the same playbook-adjacent directories.
  if ! ansible-galaxy role install \
    --role-file requirements.yml --roles-path ./roles --force; then
    echo >&2
    echo "WARNING: could not install the role from requirements.yml." >&2
    echo "Check 'src:' - it must point at a repository this container can reach." >&2
    echo "Everything else below still works; 'make syntax' will not." >&2
  fi
  ansible-galaxy collection install \
    --requirements-file requirements.yml --collections-path ./collections --upgrade
fi

echo
echo "=== toolchain ==="
ansible --version | head -1
ansible-pull --version | head -1
ansible-lint --version | head -1
yamllint --version

echo
echo "=== podman preflight ==="
# Nothing in this repo needs podman to lint or parse. It is checked because the
# only honest way to test a change here is to let a throwaway systemd container
# pull the repository and converge itself, which is what the role repositories
# use podman for too.
if podman info >/dev/null 2>&1; then
  podman info --format 'graphDriver: {{.Store.GraphDriverName}}  rootless: {{.Host.Security.Rootless}}  cgroups: {{.Host.CgroupsVersion}}'
else
  echo "podman info FAILED. A container cannot be started to test a pull." >&2
  echo "Check that the devcontainer was started with the runArgs in .devcontainer/devcontainer.json" >&2
  echo "(--device /dev/fuse, --cap-add SYS_ADMIN, --security-opt seccomp=unconfined)." >&2
fi

echo
echo "Ready. 'make lint' and 'make syntax' for the fast loop, 'make check' for a dry-run pull."
