# -*- mode: ruby -*
# vi: set ft=ruby

require 'fileutils'
require 'shellwords'
require 'yaml'

# Machine parameters. Only vm_name and box (or docker) are required, the rest is optional.
TEXT_PARAMETERS = [:vm_name, :hostname, :script, :shell, :ansible_run_on, :provider].freeze
BOOLEAN_PARAMETERS = [:dnssec_trust_anchors].freeze
# Parameters that are lists of mappings, with the keys of the mappings
LIST_PARAMETERS = {
    :box            => { :required => [:box_name], :optional => [:box_url, :architecture] },
    :docker         => { :required => [], :optional => [:image, :build_dir, :cmd, :env, :has_ssh] },
    :network        => { :required => [:network_type], :optional => [:ip, :bridge_type] },
    :ssh            => { :required => [], :optional => [:vm_username, :ssh_key_path, :ssh_key_name, :key_type, :bit] },
    :port           => { :required => [:guest, :host], :optional => [:host_ip] },
    :disk           => { :required => [:disk_size], :optional => [] },
    :resource_limit => { :required => [], :optional => [:cpu, :memory] },
    :sync           => { :required => [:src, :dst], :optional => [] },
    :file           => { :required => [:src, :dst], :optional => [] },
    :ansible        => { :required => [:group], :optional => [] }
}.freeze
NETWORK_TYPES = ["private_network", "public_network"].freeze
ARCHITECTURES = ["amd64", "arm64"].freeze
ANSIBLE_LOCATIONS = ["host", "guest"].freeze
PROVIDERS = ["virtualbox", "hyperv", "docker"].freeze
DEFAULT_PROVIDER = "virtualbox"
# Parameters that Vagrant can use only if it can log in to the machine
SSH_PARAMETERS = [:ssh, :file, :script, :shell, :ansible].freeze

WINDOWS_HOST = Vagrant::Util::Platform.windows?
# Ansible cannot run on Windows, so there it runs in the guest by default
DEFAULT_ANSIBLE_LOCATION = WINDOWS_HOST ? "guest" : "host"
# Files copied to the guest if Ansible runs there
ANSIBLE_GUEST_DIR = "/var/tmp/vagrant-playbook"
ANSIBLE_FILES = ["ansible.cfg", "vagrant_provision.yml", "roles"].freeze

SSH_DEFAULTS = {
    :vm_username  => "vagrant",
    :ssh_key_path => "vagrant-files",
    :ssh_key_name => "id_rsa",
    :key_type     => "rsa",
    :bit          => 4096
}.freeze

class MachinesConfigError < Vagrant::Errors::VagrantError
    def initialize(errors)
        @errors = errors
        super()
    end

    def error_message
        "Invalid machine configuration:\n" + @errors.map { |e| "  - #{e}" }.join("\n")
    end
end

# Read a list of machines from a YAML file
def read_machines(path)
    name = File.basename(path)
    machines = YAML.safe_load_file(path, symbolize_names: true) || []
    unless machines.is_a?(Array) && machines.all? { |m| m.is_a?(Hash) }
        raise MachinesConfigError.new(["#{name}: the file must contain a list of machines"])
    end
    machines.each_with_index do |m, i|
        raise MachinesConfigError.new(["#{name}: machine ##{i + 1}: missing 'vm_name'"]) if m[:vm_name].to_s.empty?
    end
    duplicates = machines.map { |m| m[:vm_name] }.tally.select { |_, count| count > 1 }.keys
    unless duplicates.empty?
        raise MachinesConfigError.new(duplicates.map { |d| "#{name}: duplicate vm_name '#{d}'" })
    end
    machines
rescue Errno::ENOENT
    raise MachinesConfigError.new(["#{name}: file not found"])
rescue Psych::Exception => e
    raise MachinesConfigError.new(["#{name}: #{e.message}"])
end

# Load machines.yml and apply the optional, git-ignored machines.local.yml.
# A parameter in the local file replaces the whole parameter of the same machine.
def load_machines(dir)
    machines = read_machines(File.join(dir, "machines.yml"))
    local_path = File.join(dir, "machines.local.yml")
    if File.file?(local_path)
        read_machines(local_path).each do |local|
            machine = machines.find { |m| m[:vm_name] == local[:vm_name] }
            machine ? machine.merge!(local) : machines << local
        end
    end
    # An empty parameter means the same as a missing one, so it can turn off a feature
    machines.each { |machine| machine.delete_if { |_, value| value.nil? || value == [] || value == "" } }
    validate_machines(machines)
    machines.each do |machine|
        machine[:provider] ||= DEFAULT_PROVIDER
        drop_unsupported(machine)
        machine[:hostname] ||= machine[:vm_name]
        machine[:ansible_run_on] ||= DEFAULT_ANSIBLE_LOCATION
        machine[:ssh] = machine[:ssh].map { |item| SSH_DEFAULTS.merge(item.compact) } if machine.key?(:ssh)
    end
    machines
end

def validate_machines(machines)
    errors = machines.flat_map { |machine| machine_errors(machine).map { |e| "#{machine[:vm_name]}: #{e}" } }

    ip_owners = {}
    machines.each do |machine|
        next unless machine[:network].is_a?(Array)
        machine[:network].grep(Hash).each { |net| (ip_owners[net[:ip]] ||= []) << machine[:vm_name] if net[:ip] }
    end
    ip_owners.each do |ip, names|
        errors << "IP address #{ip} is used more than once: #{names.join(', ')}" if names.length > 1
    end
    errors.concat(subnet_errors(machines))
    raise MachinesConfigError.new(errors) unless errors.empty?
end

# Docker and VirtualBox cannot use the same subnet on one host. Both create /24 networks by default.
def subnet_errors(machines)
    subnets = Hash.new { |hash, key| hash[key] = {} }
    machines.each do |machine|
        provider = machine[:provider] || DEFAULT_PROVIDER
        next unless ["docker", "virtualbox"].include?(provider) && machine[:network].is_a?(Array)
        machine[:network].grep(Hash).each do |net|
            subnet = net[:ip].to_s[/\A(\d+\.\d+\.\d+)\.\d+\z/, 1]
            (subnets[subnet][provider] ||= []) << machine[:vm_name] if subnet
        end
    end
    subnets.select { |_, providers| providers.length > 1 }.map do |subnet, providers|
        "subnet #{subnet}.0/24 cannot be used by both docker (#{providers['docker'].join(', ')}) and virtualbox (#{providers['virtualbox'].join(', ')})"
    end
end

def machine_errors(machine)
    errors = []
    known = TEXT_PARAMETERS + BOOLEAN_PARAMETERS + LIST_PARAMETERS.keys
    (machine.keys - known).each { |param| errors << "unknown parameter '#{param}'" }
    TEXT_PARAMETERS.each do |param|
        errors << "'#{param}' must be a string" if machine.key?(param) && !machine[param].is_a?(String)
    end
    BOOLEAN_PARAMETERS.each do |param|
        errors << "'#{param}' must be true or false" if machine.key?(param) && ![true, false].include?(machine[param])
    end
    provider = machine[:provider] || DEFAULT_PROVIDER
    errors << "unknown provider '#{provider}', use one of: #{PROVIDERS.join(', ')}" unless PROVIDERS.include?(provider)
    source = provider == "docker" ? :docker : :box
    errors << "missing '#{source}'" unless machine.key?(source)

    LIST_PARAMETERS.each do |param, keys|
        next unless machine.key?(param)
        items = machine[param]
        unless items.is_a?(Array) && items.all? { |item| item.is_a?(Hash) }
            errors << "'#{param}' must be a list of mappings"
            next
        end
        items.each do |item|
            (item.keys - keys[:required] - keys[:optional]).each { |key| errors << "unknown key '#{key}' in '#{param}'" }
            keys[:required].each { |key| errors << "missing '#{key}' in '#{param}'" if item[key].to_s.empty? }
        end
    end

    if machine[:network].is_a?(Array)
        machine[:network].grep(Hash).each do |net|
            type = net[:network_type].to_s
            errors << "unknown network_type '#{type}'" unless type.empty? || NETWORK_TYPES.include?(type)
            errors << "missing 'ip' in 'private_network'" if type == "private_network" && net[:ip].to_s.empty?
        end
    end
    if machine[:box].is_a?(Array)
        machine[:box].grep(Hash).map { |box| box[:architecture] }.compact.each do |arch|
            errors << "unknown architecture '#{arch}', use one of: #{ARCHITECTURES.join(', ')}" unless ARCHITECTURES.include?(arch)
        end
    end
    location = machine[:ansible_run_on]
    if location && !ANSIBLE_LOCATIONS.include?(location)
        errors << "unknown ansible_run_on '#{location}', use one of: #{ANSIBLE_LOCATIONS.join(', ')}"
    elsif location == "host" && WINDOWS_HOST
        errors << "Ansible cannot run on a Windows host, set 'ansible_run_on' to 'guest'"
    end
    if machine[:docker].is_a?(Array)
        machine[:docker].grep(Hash).each do |docker|
            errors << "set either 'image' or 'build_dir' in 'docker'" unless docker[:image].to_s.empty? ^ docker[:build_dir].to_s.empty?
            errors << "'env' in 'docker' must be a mapping" unless docker[:env].nil? || docker[:env].is_a?(Hash)
            errors << "'has_ssh' in 'docker' must be true or false" unless [nil, true, false].include?(docker[:has_ssh])
        end
    end
    [:box, :docker, :resource_limit].each do |param|
        errors << "'#{param}' can have only one item" if machine[param].is_a?(Array) && machine[param].length > 1
    end
    errors.uniq
end

# Remove the features that the provider of the machine does not have, so that the
# same machine can be used with another provider
def drop_unsupported(machine)
    dropped = []
    case machine[:provider]
    when "hyperv"
        # Vagrant can only connect the machine to an existing virtual switch
        dropped << "port" if machine.delete(:port)
        private_networks = (machine[:network] || []).select { |net| net[:network_type] == "private_network" }
        unless private_networks.empty?
            dropped << "network (private_network)"
            machine[:network] -= private_networks
        end
    when "docker"
        dropped << "disk" if machine.delete(:disk)
        unless machine[:docker][0][:has_ssh]
            SSH_PARAMETERS.each { |param| dropped << "#{param} (needs has_ssh)" if machine.delete(param) }
            machine[:dnssec_trust_anchors] = false
        end
    end
    $reported_features ||= []
    return if dropped.empty? || $reported_features.include?(machine[:vm_name])
    $stderr.puts "WARNING: '#{machine[:vm_name]}' ignores parameters that #{machine[:provider]} does not support: #{dropped.join(', ')}"
    $reported_features << machine[:vm_name]
end

# Stop if Vagrant would start the machine with another provider. It does that
# silently if the configured one is not usable on this host.
def check_provider(machine, actual)
    return if actual.to_s == machine[:provider]
    raise MachinesConfigError.new(["#{machine[:vm_name]}: the provider is '#{machine[:provider]}', but Vagrant would use '#{actual}'. " \
        "Check that #{machine[:provider]} is installed and running, and that you have the permission to use it. " \
        "If the machine was created with '#{actual}', destroy it first."])
end

# Leave out the machines whose box cannot run on the processor of this host
def select_supported(machines)
    host_arch = Vagrant::Util::Platform.architecture
    $reported_machines ||= []
    machines.select do |machine|
        # Docker machines do not use the box
        arch = machine[:box][0][:architecture] unless machine[:provider] == "docker"
        next true if arch.nil? || arch == host_arch
        unless $reported_machines.include?(machine[:vm_name])
            $stderr.puts "WARNING: '#{machine[:vm_name]}' is skipped, its box needs an #{arch} host, but this host is #{host_arch}"
            $reported_machines << machine[:vm_name]
        end
        false
    end
end

# Generate an SSH key pair on the host, unless it exists
def generate_ssh_key(ssh)
    key_path = File.join(ssh[:ssh_key_path], ssh[:ssh_key_name])
    FileUtils.mkdir_p(ssh[:ssh_key_path])
    # Lock, because parallel vagrant commands may generate the same key
    File.open(File.join(ssh[:ssh_key_path], ".lock"), File::RDWR | File::CREAT) do |lock|
        lock.flock(File::LOCK_EX)
        next if File.exist?(key_path)
        # Separate arguments, because the quoting rules of the shells differ on Windows
        command = ["ssh-keygen", "-q", "-t", ssh[:key_type].to_s, "-b", ssh[:bit].to_s, "-N", "", "-f", key_path]
        raise MachinesConfigError.new(["ssh-keygen could not create #{key_path}"]) unless system(*command)
    end
    key_path
end

# Command that adds a machine to the hosts file of the host
def hosts_file_command(ip, hostname)
    if WINDOWS_HOST
        "Add-Content -Path $env:SystemRoot\\System32\\drivers\\etc\\hosts -Value '#{ip}  #{hostname}'  (PowerShell as administrator)"
    else
        "echo '#{ip}  #{hostname}' | sudo tee -a /etc/hosts"
    end
end

# Warn about Ansible groups that no play uses, only the common plays run on them
def warn_unused_groups(groups, playbook)
    plays = YAML.safe_load_file(playbook) || []
    hosts = plays.flat_map { |play| Array(play["hosts"]).flat_map { |h| h.to_s.split(/[:,]/) } }
    $reported_groups ||= []
    (groups - hosts - $reported_groups).each do |group|
        $stderr.puts "WARNING: no play in #{File.basename(playbook)} uses the Ansible group '#{group}'"
        $reported_groups << group
    end
rescue Psych::Exception, Errno::ENOENT
    # Ansible reports playbook errors in more detail
end

# Message shown after `vagrant up`, only about the features the machine uses
def up_message(machine)
    parts = []
    if [:ssh, :file, :ansible, :shell, :script].any? { |param| machine.key?(param) }
        parts << "Machine already provisioned. Run `vagrant provision #{machine[:vm_name]}`"
    end
    if machine.key?(:port)
        parts << machine[:port].map { |p| "Forwarded port: #{p[:host_ip] || '127.0.0.1'}:#{p[:host]} -> #{p[:guest]}" }.join("\n")
        (machine[:network] || []).map { |net| net[:ip] }.compact.each do |ip|
            lines = ["The machine domain address: http://#{machine[:hostname]}/",
                     hosts_file_command(ip, machine[:hostname])]
            lines += machine[:port].map { |p| "The machine IP address: http://#{ip}:#{p[:guest]}/" }
            parts << lines.join("\n")
        end
    end
    parts.join("\n\n")
end

def ansible_playbook(instance, vm_name, groups, location, name='setup', tags=nil, playbook='./vagrant_provision.yml')
    vault_password_file = File.join(Dir.home, ".vagrant.d/vault_password_files.d/provision.txt")
    in_guest = location == "guest"
    if in_guest
        # Copy only what Ansible needs, the repository also contains the generated SSH keys
        ANSIBLE_FILES.each do |path|
            instance.vm.provision "file", source: path, destination: "#{ANSIBLE_GUEST_DIR}/#{path}"
        end
    end
    instance.vm.provision name, type: in_guest ? "ansible_local" : "ansible" do |ansible|
        ansible.provisioning_path = ANSIBLE_GUEST_DIR if in_guest
        ansible.playbook          = playbook
        ansible.config_file       = "ansible.cfg"
        ansible.galaxy_role_file  = "./roles/requirements.yml"
        ansible.galaxy_roles_path = "./roles"
        ansible.galaxy_command    = "ansible-galaxy install --role-file=%{role_file} --roles-path=%{roles_path}"
        # The vault password is never copied to the guest
        ansible.vault_password_file = vault_password_file if !in_guest && File.file?(vault_password_file)
        ansible.groups = groups
        # Provision only this machine, not every member of its groups
        ansible.limit = vm_name
        unless tags.nil? || tags == ''
            ansible.tags  = tags
        end
    end
end

Vagrant.configure("2") do |config|
    config.vm.box_check_update = true
    machines = select_supported(load_machines(__dir__))

    # Ansible group name => names of the machines in the group
    ansible_groups = {}
    machines.each do |machine|
        (machine[:ansible] || []).each { |a| (ansible_groups[a[:group]] ||= []) << machine[:vm_name] }
    end
    warn_unused_groups(ansible_groups.keys, File.join(__dir__, "vagrant_provision.yml"))

    machines.each do |machine|
        config.vm.define machine[:vm_name] do |node|
            node.trigger.after :destroy do |trigger|
                trigger.name = "Running #{machine[:vm_name]} VM trigger"
                trigger.ruby do
                    FileUtils.rm_rf("ansible.log")
                end
            end

            node.trigger.before :up do |trigger|
                trigger.name = "Checking the provider of #{machine[:vm_name]}"
                trigger.ruby { |_env, vm| check_provider(machine, vm.provider_name) }
            end

            unless machine[:provider] == "docker"
                node.vm.box = machine[:box][0][:box_name]
                node.vm.box_url = machine[:box][0][:box_url] if machine[:box][0].key?(:box_url)
            end
            node.vm.hostname = machine[:hostname]

            if (machine[:network].is_a?(Array))
                machine[:network].each do |net|
                    if(net[:network_type] == "private_network")
                        node.vm.network net[:network_type], ip: net[:ip], auto_config: true
                    end
                    if(net[:network_type] == "public_network")
                        node.vm.network net[:network_type], bridge: net[:bridge_type]
                    end
                end
            end

            # Must run first, because the other provisioners may need name resolution
            unless machine[:dnssec_trust_anchors] == false
                node.vm.provision "shell", path: "scripts/dnssec_trust_anchors.sh"
            end

            if (machine[:ssh].is_a?(Array))
                machine[:ssh].each do |sh|
                    key_path = generate_ssh_key(sh)
                    node.vm.provision "shell" do |s|
                        ssh_pub_key = File.readlines("#{key_path}.pub").first.strip
                        authorized_keys = "/home/#{sh[:vm_username]}/.ssh/authorized_keys"
                        s.inline = "grep -qxF '#{ssh_pub_key}' #{authorized_keys} || echo '#{ssh_pub_key}' >> #{authorized_keys}"
                    end
                end
            end

            if (machine[:file].is_a?(Array))
                machine[:file].each do |f|
                    node.vm.provision "file", source: "#{f[:src]}", destination: "#{f[:dst]}"
                end
            end

            # Do not share the whole repository (it contains the generated SSH keys)
            node.vm.synced_folder ".", "/vagrant", disabled: true
            if (machine[:sync].is_a?(Array))
                machine[:sync].each do |s|
                    node.vm.synced_folder "#{s[:src]}", "#{s[:dst]}", create: true
                end
            end

            if (machine[:disk].is_a?(Array))
                machine[:disk].each_with_index do |d, index|
                    node.vm.disk :disk, name: "disk-#{index}", size: "#{d[:disk_size]}GB"
                end
            end

            if (machine[:port].is_a?(Array))
                machine[:port].each do |p|
                    node.vm.network :forwarded_port, guest: "#{p[:guest]}", host: "#{p[:host]}", host_ip: p[:host_ip] || "127.0.0.1"
                end
            end

            if (machine[:ansible].is_a?(Array))
                ansible_playbook(node, machine[:vm_name], ansible_groups, machine[:ansible_run_on])
            end

            node.vm.provision "shell", inline: machine[:shell] if machine.key?(:shell)
            node.vm.provision "shell", path: machine[:script] if machine.key?(:script)

            message = up_message(machine)
            node.vm.post_up_message = message unless message.empty?

            # Define only the provider of the machine, because Vagrant selects from the defined ones
            limit = (machine[:resource_limit] || [{}]).first
            case machine[:provider]
            when "virtualbox"
                node.vm.provider "virtualbox" do |vbox|
                    vbox.name = machine[:vm_name]
                    vbox.linked_clone = true
                    vbox.default_nic_type = "virtio"
                    vbox.memory = limit[:memory] if limit[:memory]
                    vbox.cpus = limit[:cpu] if limit[:cpu]
                end
            when "hyperv"
                node.vm.provider "hyperv" do |hyperv|
                    hyperv.vmname = machine[:vm_name]
                    hyperv.linked_clone = true
                    hyperv.memory = limit[:memory] if limit[:memory]
                    hyperv.cpus = limit[:cpu] if limit[:cpu]
                end
            when "docker"
                options = machine[:docker][0]
                node.vm.provider "docker" do |docker|
                    docker.name = machine[:vm_name]
                    docker.image = options[:image] if options[:image]
                    docker.build_dir = File.expand_path(options[:build_dir], __dir__) if options[:build_dir]
                    docker.cmd = Shellwords.split(options[:cmd].to_s) if options[:cmd]
                    docker.env = options[:env].to_h { |key, value| [key.to_s, value.to_s] } if options[:env]
                    docker.has_ssh = options[:has_ssh] == true
                    docker.create_args = []
                    docker.create_args += ["--memory", "#{limit[:memory]}m"] if limit[:memory]
                    docker.create_args += ["--cpus", limit[:cpu].to_s] if limit[:cpu]
                end
            end
        end
    end
end
