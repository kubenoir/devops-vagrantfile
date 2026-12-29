# devops_vagrantfile

Create a local development environment with Vagrant and VirtualBox, Hyper-V or Docker. The machines are described in [machines.yml](machines.yml), created by the [Vagrantfile](Vagrantfile) and provisioned with Ansible. This document is for developers who run or extend the environment.

## Prerequisites

- At least one provider, see [Providers](#providers): VirtualBox 7.2 or later (default), Hyper-V or Docker
- Vagrant 2.4 or later. On Apple Silicon, install the `arm64` package, because Vagrant selects the boxes by its own architecture
- Only for machines with `ansible` that is run on the host: Ansible, including the `ansible.posix` collection (used by the `profile_tasks` callback)
- Only for machines with `ssh`: `ssh-keygen`

Checked on Linux with Vagrant 2.4.9, VirtualBox 7.2.20 and ansible-core 2.22.1 by starting and provisioning the machines.

### Supported hosts

| Host                  | Guests  | Ansible runs by default on | Status |
| --------------------- | ------- | -------------------------- | ------ |
| Linux x86_64          | `amd64` | Host                       | Tested with real machines |
| Windows x86_64        | `amd64` | Guest                      | Only the configuration is checked, in CI |
| macOS (Apple Silicon) | `arm64` | Host                       | Only the configuration is checked, in CI |

VirtualBox cannot run `amd64` guests on Apple Silicon. Use a box that is available for both architectures, for example `bento/ubuntu-24.04`. Vagrant then downloads the right one.

## Installation

1. Clone the repository and enter its directory.
2. Validate the configuration:

   ```bash
   vagrant validate
   ```

Vagrant installs the Ansible roles from [roles/requirements.yml](roles/requirements.yml) during provisioning.

## Configuration

### Machines

| Name          | Box                  | Private IP      | Provisioning             |
| ------------- | -------------------- | --------------- | ------------------------ |
| `flatcar`     | `flatcar-alpha`      | `192.168.56.10` | None, skipped on `arm64` hosts |
| `test-server` | `bento/ubuntu-24.04` | `192.168.56.11` | Ansible: Docker          |
| `test-client` | `bento/ubuntu-24.04` | `192.168.56.12` | Ansible: nginx, shell    |

By default, the machines are reachable only from the host and from each other. The host port `8888` is forwarded to port `80` of `test-client`, and the `shared` directory is synced to `/home/vagrant/shared`. Vagrant creates `shared` on the first start, and Git ignores it.

### Machine parameters

Each item of the list in [machines.yml](machines.yml) is one machine. Only `vm_name` and `box` are required, or `docker` instead of `box` for containers. Every other parameter is optional, and a feature is used only if its parameter is present.

| Parameter              | Type            | Keys (**required** in each item) | Description |
| ---------------------- | --------------- | -------------------------------- | ----------- |
| `vm_name`              | string          |                                  | Name in Vagrant and in the provider |
| `provider`             | `virtualbox`, `hyperv`, `docker` |                 | See [Providers](#providers) (default: `virtualbox`) |
| `box`                  | list, one item  | **`box_name`**, `box_url`, `architecture` | Vagrant box. Set `architecture` (`amd64` or `arm64`) if the box supports only that one. The machine is then skipped with a warning on other hosts |
| `docker`               | list, one item  | `image`, `build_dir`, `cmd`, `env`, `has_ssh` | Container, see [Docker](#docker). Required for the `docker` provider instead of `box` |
| `hostname`             | string          |                                  | Hostname of the guest (default: `vm_name`) |
| `network`              | list            | **`network_type`**, `ip`, `bridge_type` | `private_network` needs `ip`, `public_network` uses `bridge_type`. Without it, only the NAT network of VirtualBox is used |
| `ssh`                  | list            | `vm_username`, `ssh_key_path`, `ssh_key_name`, `key_type`, `bit` | Key pair generated on the host and authorized in the guest (defaults: `vagrant`, `vagrant-files`, `id_rsa`, `rsa`, `4096`) |
| `port`                 | list            | **`guest`**, **`host`**, `host_ip` | Forwarded port, bound to `host_ip` on the host (default: `127.0.0.1`) |
| `disk`                 | list            | **`disk_size`** (GiB)            | Extra disks, attached to the storage controller of the boot disk |
| `resource_limit`       | list, one item  | `cpu`, `memory` (MiB)            | A missing key keeps the value of the box |
| `sync`                 | list            | **`src`**, **`dst`**             | Synced folder, `src` is created if missing. The repository itself is not shared by default |
| `file`                 | list            | **`src`**, **`dst`**             | File copied to the guest |
| `script`               | string          |                                  | Path of a shell script run in the guest |
| `shell`                | string          |                                  | Inline shell commands run in the guest |
| `ansible`              | list            | **`group`**                      | Ansible groups of the machine, only for Debian-based guests |
| `ansible_run_on`       | `host`, `guest` |                                  | Where Ansible runs (default: `guest` on Windows, otherwise `host`), see [Ansible in the guest](#ansible-in-the-guest) |
| `dnssec_trust_anchors` | `true`, `false` |                                  | Install the current DNSSEC root keys if the guest validates DNSSEC (default: `true`). Without them, name resolution fails in some older boxes, for example `generic/ubuntu2204` |

Examples:

- [examples/machines.minimal.yml](examples/machines.minimal.yml): only the required parameters
- [examples/machines.full.yml](examples/machines.full.yml): every parameter of a VirtualBox machine
- [examples/machines.hyperv.yml](examples/machines.hyperv.yml) and [examples/machines.docker.yml](examples/machines.docker.yml): the other providers

Notes:

- For a box that is not in the Vagrant registry, also set `box_url`, as in the `flatcar` machine.
- The Ansible inventory groups are built from the `ansible` parameters. `group` must match a `hosts` value in [vagrant_provision.yml](vagrant_provision.yml), otherwise Vagrant prints a warning and only the common plays (`hosts: all`) run on the machine.
- Ansible is needed on the host only if a machine uses `ansible` and `ansible_run_on` is `host`.

### Ansible in the guest

With `ansible_run_on: guest`, no Ansible is needed on the host. Vagrant installs Ansible in the machine, on Ubuntu from the `ppa:ansible/ansible` repository. It copies [ansible.cfg](ansible.cfg), [vagrant_provision.yml](vagrant_provision.yml) and the `roles` directory to `/var/tmp/vagrant-playbook`, and runs the playbook there.

If the playbook needs other files, add them to `ANSIBLE_FILES` in the [Vagrantfile](Vagrantfile). The vault password file is never copied to the guest, so use `host` for playbooks with encrypted content. On Windows, that requires running Vagrant in WSL, which is not tested here.

### Providers

Set `provider` to select how a machine is created. Machines with different providers can be used together. If a provider does not support a feature, Vagrant prints a warning and leaves the feature out, so a machine can be moved to another provider without removing its parameters.

| Feature                       | `virtualbox` | `hyperv` | `docker` |
| ----------------------------- | ------------ | -------- | -------- |
| Hosts                         | Linux, Windows, macOS | Windows Pro, Enterprise or Education | Linux, Windows, macOS |
| Source of the machine         | `box`        | `box`, must support `hyperv` | `docker`, `box` is ignored |
| `resource_limit`              | Yes          | Yes      | Yes      |
| `disk`                        | Yes          | Yes      | No       |
| `private_network`             | Yes          | No       | Yes      |
| `public_network`              | Yes          | Yes, `bridge_type` is the name of the virtual switch | Yes, asks for the gateway and the IP range |
| `port`                        | Yes          | No, use the IP address of the machine | Yes |
| `sync`                        | Yes          | Yes, over SMB, asks for the Windows user name and password | Yes |
| `ssh`, `file`, `script`, `shell`, `ansible` | Yes | Yes   | Only with `has_ssh: true` |
| Tested with real machines     | Yes, on Linux | No      | Yes, on Linux |

Examples: [examples/machines.hyperv.yml](examples/machines.hyperv.yml), [examples/machines.docker.yml](examples/machines.docker.yml).

`vagrant up` stops with an error if the configured provider is not usable on the host. To change the provider of an existing machine, destroy the machine first. This deletes the data on it.

#### Hyper-V

Run Vagrant as administrator, or as a member of the `Hyper-V Administrators` group. `bento/ubuntu-24.04` is not available for Hyper-V. `generic/ubuntu2204` is, but only for `amd64`.

#### Docker

`docker` has one item with these keys. Either `image` or `build_dir` is required:

| Key         | Description |
| ----------- | ----------- |
| `image`     | Name of a ready-made image |
| `build_dir` | Directory of a `Dockerfile`, relative to the repository |
| `cmd`       | Command to run instead of the default one of the image |
| `env`       | Environment variables, a mapping. Put secrets only in `machines.local.yml` |
| `has_ssh`   | `true` if the image runs an SSH server that accepts the key of Vagrant (default: `false`) |

Most images have no SSH server. To provision a container, build [docker/ubuntu-ssh](docker/ubuntu-ssh/Dockerfile) and set `has_ssh: true`. The containers have no systemd and no Docker inside, so the `client` Ansible group works in them, but the `server` group does not.

On Linux, the `vagrant` user of the image (UID 1000) can write a synced folder only if your user also has UID 1000. Otherwise change the UID in the `Dockerfile`.

For `private_network`, use a subnet that no other network of the host uses. The `192.168.56.0/24` subnet usually belongs to VirtualBox, so change the IP address when you move a machine from VirtualBox to Docker.

### Local overrides

Put settings that are specific to your host into `machines.local.yml`, next to [machines.yml](machines.yml). The file is optional and ignored by Git. It has the same format, and machines are matched by `vm_name`:

- A parameter in the local file replaces the whole parameter of the machine. Lists are not merged, so repeat every item you want to keep.
- Parameters that are not in the local file keep their value from [machines.yml](machines.yml).
- An empty parameter turns the feature off, for example `ansible: []`.
- A machine with a new `vm_name` is added.

#### Bridged network

This example connects `test-client` to the local network through the host interface `wlan0`. Other devices on that network can then reach every open port of the machine, including SSH, where the box allows password login. Change the password of the `vagrant` user or disable password login first:

```yaml
- vm_name: test-client
  network:
    - network_type: public_network
      bridge_type: wlan0
    - network_type: private_network
      ip: 192.168.56.12
```

#### Private key in the guest

The key pair in `vagrant-files` is generated on the host, and only its public key is authorized in `test-client`. If you need the private key inside the machine, for example to log in from there to another machine, copy it explicitly:

```yaml
- vm_name: test-client
  file:
    - src: vagrant-files/id_rsa
      dst: /home/vagrant/.ssh/id_rsa
```

Anyone with access to the machine can then read the key. To use both examples, put the parameters under one `test-client` item, because a `vm_name` can appear only once in the file.

### Validation

Every `vagrant` command that loads the [Vagrantfile](Vagrantfile) checks the merged configuration first. It stops with a list of errors if a required parameter or key is missing, a parameter or key is unknown (for example, because of a typo) or has the wrong type or value, or a `vm_name` or IP address is used more than once.

### Ansible Vault

If `~/.vagrant.d/vault_password_files.d/provision.txt` exists, it is used as the vault password file when Ansible runs on the host. Otherwise no vault password is used.

## Usage

Start one machine:

```bash
vagrant up test-server
```

Run the provisioning again:

```bash
vagrant provision test-server
```

Log in:

```bash
vagrant ssh test-server
```

Stop a machine:

```bash
vagrant halt test-server
```

Delete a machine and its attached disks:

```bash
vagrant destroy test-server
```

Without a machine name, these commands apply to all machines, except `vagrant ssh`, which needs a name.

## Development

[CI](.github/workflows/ci.yml) checks every pull request with `yamllint`, `shellcheck`, `ansible-lint`, a playbook and a Ruby syntax check, and `vagrant validate` on Linux, Windows and macOS for [machines.yml](machines.yml) and the [examples](examples/). On the same systems, [tests/config.sh](tests/config.sh) checks how the [Vagrantfile](Vagrantfile) handles good and bad configurations. CI also starts the [Docker example](examples/machines.docker.yml) with [tests/docker.sh](tests/docker.sh). It does not start VirtualBox and Hyper-V machines and does not check their provider options.

To run the checks locally, use Python 3.13 or later:

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r .github/lint-requirements.txt
ansible-galaxy role install -r roles/requirements.yml -p roles
yamllint --strict .
shellcheck install.sh scripts/*.sh tests/*.sh .github/*.sh
ansible-playbook --syntax-check -i localhost, vagrant_provision.yml
ansible-lint --offline
vagrant validate
tests/config.sh
```

To start and check the Docker example, run the script below. It needs Docker and Ansible on a Linux host. It works in a temporary copy and removes its containers at the end:

```bash
tests/docker.sh
```

If you change the parameters or the validation in the [Vagrantfile](Vagrantfile), add a case to [tests/config.sh](tests/config.sh). It starts no machines and does not change your `machines.yml`.

If you add an Ansible role to [roles/requirements.yml](roles/requirements.yml), also exclude it in [.ansible-lint.yml](.ansible-lint.yml), and in [.yamllint.yml](.yamllint.yml) if its name does not start with `geerlingguy.`.

## Troubleshooting

- **Vagrant uses a machine of another directory:** Vagrant also accepts the beginning of a machine ID as a name. Do not use a short `vm_name` that contains only the characters `0-9` and `a-f`, for example `a` or `db`.
- **The box of an existing machine has changed:** Vagrant keeps using the old box until the machine is recreated. Run `vagrant destroy` and `vagrant up`. This deletes the data on the machine.
- **An extra disk keeps its old size after `disk_size` is reduced:** Vagrant can only grow disks. Destroy and recreate the machine to get smaller disks. This deletes the data on them.
