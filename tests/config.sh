#!/bin/bash
# Check how the Vagrantfile handles good and bad machine configurations. No machine is started.
# It works in a temporary directory, so machines.yml and machines.local.yml are not changed.
# Keep it compatible with Bash 3.2, because that is the version on macOS.
set -euo pipefail

cd "$(dirname "$0")/.."
work_dir=$(mktemp -d)
trap 'cd / && rm -rf "$work_dir"' EXIT
cp -R Vagrantfile vagrant_provision.yml ansible.cfg install.sh scripts roles docker "$work_dir"
cd "$work_dir"

count=0
failed=0

# check <name> <valid|invalid> [text]...
# Reads machines.yml from the standard input. Each text must be in the output, or must not be if it starts with "!".
# Set LOCAL to the content of machines.local.yml.
check() {
    local name=$1 expected=$2 result=valid problems="" output text
    shift 2
    cat > machines.yml
    rm -f machines.local.yml
    if [ -n "${LOCAL:-}" ]; then
        printf '%s\n' "$LOCAL" > machines.local.yml
    fi

    output=$(vagrant validate --ignore-provider 2>&1) || result=invalid
    if [ "$result" != "$expected" ]; then
        problems="  expected $expected, but it is $result"$'\n'
    fi
    # A crash of the Vagrantfile is also "invalid", but it must never happen
    if [ "$result" = invalid ] && ! grep -qF "Invalid machine configuration:" <<<"$output"; then
        problems="$problems  no clear error message"$'\n'
    fi
    for text in "$@"; do
        if [ "${text#!}" != "$text" ]; then
            if grep -qF -- "${text#!}" <<<"$output"; then
                problems="$problems  unexpected text: ${text#!}"$'\n'
            fi
        elif ! grep -qF -- "$text" <<<"$output"; then
            problems="$problems  missing text: $text"$'\n'
        fi
    done

    count=$((count + 1))
    if [ -z "$problems" ]; then
        echo "ok: $name"
    else
        failed=$((failed + 1))
        printf 'FAILED: %s\n%s--- output ---\n%s\n--------------\n' "$name" "$problems" "$output"
    fi
}

### Structure of the file

check "only the required parameters" valid "!WARNING" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
YAML

check "not a list" invalid "machines.yml: the file must contain a list of machines" <<'YAML'
vm_name: first
YAML

check "YAML syntax error" invalid "machines.yml:" <<'YAML'
- vm_name: "first
YAML

check "missing vm_name" invalid "machine #2: missing 'vm_name'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
- box:
    - box_name: example/box
YAML

check "duplicate vm_name" invalid "duplicate vm_name 'first'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
- vm_name: first
  box:
    - box_name: example/box
YAML

### Parameters

check "all errors are listed" invalid \
    "first: unknown parameter 'hostnam'" \
    "first: unknown key 'cpus' in 'resource_limit'" \
    "first: missing 'disk_size' in 'disk'" \
    "first: 'port' must be a list of mappings" \
    "first: 'shell' must be a string" \
    "first: 'dnssec_trust_anchors' must be true or false" \
    "second: missing 'box'" <<'YAML'
- vm_name: first
  hostnam: typo
  box:
    - box_name: example/box
  resource_limit:
    - cpus: 1
  disk:
    - size: 10
  port:
    guest: 80
  shell: [ls]
  dnssec_trust_anchors: maybe
- vm_name: second
YAML

check "more than one box and resource_limit" invalid \
    "'box' can have only one item" "'resource_limit' can have only one item" <<'YAML'
- vm_name: first
  box:
    - box_name: example/one
    - box_name: example/two
  resource_limit:
    - cpu: 1
    - memory: 1024
YAML

check "only cpu is limited" valid <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  resource_limit:
    - cpu: 1
YAML

check "empty parameters" valid "!WARNING" <<'YAML'
- vm_name: first
  hostname:
  box:
    - box_name: example/box
  network: []
  ssh: []
  port: []
  disk: []
  resource_limit: []
  sync: []
  file: []
  script: ""
  shell:
  ansible: []
YAML

### Network

check "wrong network parameters" invalid \
    "first: unknown network_type 'privat_network'" "second: missing 'ip' in 'private_network'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  network:
    - network_type: privat_network
- vm_name: second
  box:
    - box_name: example/box
  network:
    - network_type: private_network
YAML

check "duplicate IP address" invalid "IP address 192.168.56.10 is used more than once: first, second" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  network:
    - network_type: private_network
      ip: 192.168.56.10
- vm_name: second
  box:
    - box_name: example/box
  network:
    - network_type: private_network
      ip: 192.168.56.10
YAML

check "subnet shared by docker and virtualbox" invalid \
    "subnet 192.168.56.0/24 cannot be used by both docker (second) and virtualbox (first)" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  network:
    - network_type: private_network
      ip: 192.168.56.10
- vm_name: second
  provider: docker
  docker:
    - image: example/image
  network:
    - network_type: private_network
      ip: 192.168.56.11
YAML

check "separate subnets of docker and virtualbox" valid <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  network:
    - network_type: private_network
      ip: 192.168.56.10
- vm_name: second
  provider: docker
  docker:
    - image: example/image
  network:
    - network_type: private_network
      ip: 172.30.56.11
YAML

### Architecture

VAGRANT_HOST_ARCHITECTURE=arm64 check "box of another architecture is skipped" valid \
    "WARNING: 'first' is skipped, its box needs an amd64 host, but this host is arm64" "!'second'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
      architecture: amd64
- vm_name: second
  box:
    - box_name: example/box
      architecture: arm64
YAML

check "unknown architecture" invalid "unknown architecture 'x86', use one of: amd64, arm64" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
      architecture: x86
YAML

### Providers

check "unknown provider" invalid "unknown provider 'kvm', use one of: virtualbox, hyperv, docker" <<'YAML'
- vm_name: first
  provider: kvm
  box:
    - box_name: example/box
YAML

check "wrong docker parameters" invalid \
    "first: missing 'docker'" \
    "second: set either 'image' or 'build_dir' in 'docker'" \
    "second: 'env' in 'docker' must be a mapping" \
    "second: 'has_ssh' in 'docker' must be true or false" \
    "third: set either 'image' or 'build_dir' in 'docker'" <<'YAML'
- vm_name: first
  provider: docker
  box:
    - box_name: example/box
- vm_name: second
  provider: docker
  docker:
    - image: example/image
      build_dir: docker/ubuntu-ssh
      env: text
      has_ssh: 1
- vm_name: third
  provider: docker
  docker:
    - image:
YAML

check "docker without SSH ignores provisioning" valid \
    "WARNING: 'first' ignores parameters that docker does not support: disk, script (needs has_ssh), ansible (needs has_ssh)" <<'YAML'
- vm_name: first
  provider: docker
  docker:
    - image: example/image
  disk:
    - disk_size: 10
  script: install.sh
  ansible:
    - group: client
YAML

check "docker with SSH supports provisioning" valid "!WARNING" <<'YAML'
- vm_name: first
  provider: docker
  docker:
    - build_dir: docker/ubuntu-ssh
      has_ssh: true
  script: install.sh
  ansible:
    - group: client
YAML

check "hyperv ignores ports and private networks" valid \
    "WARNING: 'first' ignores parameters that hyperv does not support: port, network (private_network)" <<'YAML'
- vm_name: first
  provider: hyperv
  box:
    - box_name: example/box
  network:
    - network_type: public_network
      bridge_type: Default Switch
    - network_type: private_network
      ip: 192.168.56.10
  port:
    - guest: 80
      host: 8080
YAML

### Ansible

check "unknown ansible_run_on" invalid "unknown ansible_run_on 'gest', use one of: host, guest" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  ansible_run_on: gest
YAML

check "unused Ansible group" valid \
    "WARNING: no play in vagrant_provision.yml uses the Ansible group 'databases'" "!group 'server'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  ansible:
    - group: server
    - group: databases
YAML

### SSH keys

check "SSH key with the default parameters" valid <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  ssh:
    - vm_username: vagrant
YAML
if [ ! -s vagrant-files/id_rsa ] || ! ssh-keygen -y -P "" -f vagrant-files/id_rsa > /dev/null; then
    echo "FAILED: the generated key is missing or has a passphrase"
    failed=$((failed + 1))
fi

check "SSH key cannot be generated" invalid "ssh-keygen could not create" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  ssh:
    - ssh_key_name: other
      key_type: unknown
YAML

### machines.local.yml

LOCAL='- vm_name: first
  ansible: []' check "local file turns off a feature" valid "!WARNING" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
  ansible:
    - group: databases
YAML

LOCAL='- vm_name: first
  provider: docker
  docker:
    - image: example/image
- vm_name: second
  hostnam: typo' check "local file changes and adds machines" invalid \
    "second: unknown parameter 'hostnam'" "second: missing 'box'" "!first:" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
YAML

LOCAL='- hostname: first' check "error in the local file" invalid "machines.local.yml: machine #1: missing 'vm_name'" <<'YAML'
- vm_name: first
  box:
    - box_name: example/box
YAML

echo "$count configurations checked, $failed failed"
[ "$failed" -eq 0 ]
