#!/bin/bash
# Start examples/machines.docker.yml with real containers and check the result.
# It works in a temporary copy of the repository, so machines.yml and your machines are not changed.
set -euo pipefail

cd "$(dirname "$0")/.."
work_dir=$(mktemp -d)

cleanup() {
    status=$?
    trap - EXIT
    cd "$work_dir"
    # Without a Vagrantfile nothing was started
    if [ -f Vagrantfile ] && ! vagrant destroy --force; then
        echo "FAILED: could not remove the containers, see $work_dir" >&2
        exit 1
    fi
    cd /
    rm -rf "$work_dir"
    exit "$status"
}
trap cleanup EXIT

fail() {
    echo "FAILED: $*" >&2
    exit 1
}

check_http() {
    curl --fail --silent --show-error --output /dev/null --retry 5 --retry-delay 2 --retry-all-errors \
        --max-time 10 "$1" || fail "$1 does not respond"
    echo "OK: $1 responds"
}

# Tracked and new files, but not the ignored ones (keys, local overrides, state of Vagrant)
git ls-files -z --cached --others --exclude-standard | xargs -0 cp --parents --target-directory="$work_dir"
cd "$work_dir"
cp examples/machines.docker.yml machines.yml

vagrant up

check_http http://127.0.0.1:8081/
check_http http://127.0.0.1:8082/
check_http http://172.30.56.10/

# The second run must not change anything
vagrant provision container | tee provision.log
grep -qE '^container +: ok=[1-9][0-9]* +changed=0 +unreachable=0 +failed=0 ' provision.log \
    || fail "the playbook is not idempotent"
echo "OK: the playbook is idempotent"
