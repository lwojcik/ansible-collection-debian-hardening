#!/bin/sh
# Installs this collection and runs the Molecule scenario. Needs Docker.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
export ANSIBLE_COLLECTIONS_PATH="$root/.ansible/collections"
export ANSIBLE_ROLES_PATH="$root/.ansible/roles"

ansible-galaxy collection install -r "$root/extensions/molecule/requirements.yml" -p "$ANSIBLE_COLLECTIONS_PATH"
ansible-galaxy role install -r "$root/extensions/molecule/requirements.yml" -p "$ANSIBLE_ROLES_PATH" --force
ansible-galaxy collection install "$root" -p "$ANSIBLE_COLLECTIONS_PATH" --force

# With JUNIT_OUTPUT_DIR set, write the "Assert ..." tasks as JUnit test results.
if [ -n "${JUNIT_OUTPUT_DIR:-}" ]; then
    mkdir -p "$JUNIT_OUTPUT_DIR"
    JUNIT_OUTPUT_DIR=$(cd "$JUNIT_OUTPUT_DIR" && pwd)
    export JUNIT_OUTPUT_DIR
    export ANSIBLE_CALLBACKS_ENABLED=ansible.builtin.junit
    export JUNIT_TEST_CASE_PREFIX=Assert
fi

cd "$root/extensions"
trap 'molecule destroy' EXIT
molecule destroy
molecule create
molecule prepare
molecule converge -- --check # A server without the hardening.
molecule converge
molecule idempotence
molecule idempotence -- --check # A hardened one: nothing to report.
molecule verify
env -u ANSIBLE_CALLBACKS_ENABLED molecule side-effect
