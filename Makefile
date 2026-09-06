# Helpers for working on this repository. None of these touch a managed host;
# they check that what a host would pull is valid before it is committed.
#
#   make setup    one-off: install the Python and Ansible dependencies
#   make deps     install the role and collections into this checkout
#   make lint     yamllint + ansible-lint
#   make syntax   parse local.yml the way a pull would
#   make check    a dry-run pull against this machine
#   make clean    remove the fetched dependencies

.PHONY: setup deps lint syntax check clean all

all: lint syntax

setup:
	bash .devcontainer/post-create.sh

deps:
	ansible-galaxy role install --role-file requirements.yml --roles-path ./roles --force
	ansible-galaxy collection install --requirements-file requirements.yml --collections-path ./collections --upgrade

lint:
	yamllint .
	ansible-lint .

syntax: deps
	ansible-playbook --syntax-check --inventory inventory/hosts.yml local.yml

# A real run, in check mode, against the machine you are sitting at. Expect
# 'changed' predictions - this reports what a pull would do, it does not do it.
check: deps
	ansible-playbook --check --diff --inventory inventory/hosts.yml local.yml

clean:
	rm -rf ./roles ./collections
