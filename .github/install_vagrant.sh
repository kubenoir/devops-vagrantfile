#!/bin/bash
# Install the latest Vagrant release on an Ubuntu runner, to notice incompatibilities early
set -euo pipefail

keyring=/usr/share/keyrings/hashicorp-archive-keyring.gpg
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o "$keyring"
echo "deb [arch=amd64 signed-by=$keyring] https://apt.releases.hashicorp.com noble main" \
    | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt-get update
sudo apt-get install -y vagrant
