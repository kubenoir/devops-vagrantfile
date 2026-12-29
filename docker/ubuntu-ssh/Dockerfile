# Ubuntu image that Vagrant can log in to over SSH, for machines with the docker provider.
# It has no systemd, so services are managed with their init scripts.
FROM ubuntu:24.04

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates curl iproute2 openssh-server python3 sudo \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /run/sshd \
    && rm -f /etc/ssh/ssh_host_*

# UID 1000 is usually the first user of a Linux host, so both can write the synced folders
RUN userdel --remove ubuntu \
    && useradd --create-home --shell /bin/bash --uid 1000 vagrant \
    && echo 'vagrant ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/vagrant \
    && chmod 0440 /etc/sudoers.d/vagrant \
    && install -d -m 0700 -o vagrant -g vagrant /home/vagrant/.ssh

# The public, insecure key of Vagrant. Vagrant replaces it with a new key on the first start.
# Source: https://github.com/hashicorp/vagrant/tree/main/keys
RUN echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN1YdxBpNlzxDqfJyw/QKow1F+wvG9hXGoqiysfJOn5Y vagrant insecure public key' \
        > /home/vagrant/.ssh/authorized_keys \
    && chown vagrant:vagrant /home/vagrant/.ssh/authorized_keys \
    && chmod 0600 /home/vagrant/.ssh/authorized_keys

EXPOSE 22

# Generate the host keys at the first start, so that they are not shared through the image
CMD ["/bin/sh", "-c", "ssh-keygen -A && exec /usr/sbin/sshd -D -e -o PasswordAuthentication=no -o PermitRootLogin=no"]
