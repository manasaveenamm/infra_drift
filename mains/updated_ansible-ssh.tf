
# 1. Automatically find your Default VPC in the Mumbai region
data "aws_vpc" "selected" {
  default = true
}

# 2. Fetch the latest official Ubuntu 24.04 LTS AMI for ap-south-1 (Mumbai)
data "aws_ami" "ubuntu_24" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# 3. Reference the existing 'mykp' key pair in Mumbai
data "aws_key_pair" "mykp" {
  key_name = "mykp"
}

# 4. Create a Security Group inside your specific VPC
resource "aws_security_group" "ansible_sg" {
  name        = "ansible-cluster-sg"
  description = "Security group for Ansible Controller and Nodes"
  vpc_id      = data.aws_vpc.selected.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    self      = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- AUTOMATION KEYS VARIABLES ---
# Generates the internal key pair shared between the controller and node instances
resource "tls_private_key" "ansible_sharing_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# 5. Provision the Ansible Controller
resource "aws_instance" "controller" {
  ami               = data.aws_ami.ubuntu_24.id
  instance_type     = "t3.micro" 
  availability_zone = "ap-south-1a"
  key_name = data.aws_key_pair.mykp.key_name

  vpc_security_group_ids = [aws_security_group.ansible_sg.id]

  # Installs Ansible and writes the node private IPs into the inventory cleanly
  user_data = <<-EOF
    #!/bin/bash
    # 1. Set up SSH Directory and keys
    mkdir -p /home/ubuntu/.ssh
    echo "${tls_private_key.ansible_sharing_key.private_key_pem}" > /home/ubuntu/.ssh/id_rsa
    echo "${tls_private_key.ansible_sharing_key.public_key_openssh}" > /home/ubuntu/.ssh/id_rsa.pub
    cat /home/ubuntu/.ssh/id_rsa.pub >> /home/ubuntu/.ssh/authorized_keys
    
    # Set proper SSH permissions
    chmod 700 /home/ubuntu/.ssh
    chmod 600 /home/ubuntu/.ssh/id_rsa
    chmod 644 /home/ubuntu/.ssh/id_rsa.pub
    chown -R ubuntu:ubuntu /home/ubuntu/.ssh

    # 2. Prevent apt locks and install Ansible
    apt-get update -y
    apt-get install -y software-properties-common
    apt-add-repository --yes --update ppa:ansible/ansible
    apt-get install -y ansible

    # 3. Configure the default Ansible Inventory file using clean echos
    mkdir -p /etc/ansible
    echo "[webservers]" > /etc/ansible/hosts
    %{ for ip in aws_instance.nodes[*].private_ip ~}
    echo "${ip} ansible_user=ubuntu" >> /etc/ansible/hosts
    %{ endfor ~}

    # 4. Disable strict host key checking for convenience in lab environments
    mkdir -p /etc/ansible
    if [ ! -f /etc/ansible/ansible.cfg ]; then
      echo -e "[defaults]\nhost_key_checking = False" > /etc/ansible/ansible.cfg
    else
      sed -i 's/#host_key_checking = False/host_key_checking = False/g' /etc/ansible/ansible.cfg
    fi
  EOF

  tags = {
    Name = "Ansible-Controller"
  }

  depends_on = [aws_instance.nodes]
}

# 6. Provision 3 Ansible Nodes
resource "aws_instance" "nodes" {
  count             = 3
  ami               = data.aws_ami.ubuntu_24.id
  instance_type     = "t3.micro" 
  availability_zone = "ap-south-1a"
  key_name = data.aws_key_pair.mykp.key_name
  vpc_security_group_ids = [aws_security_group.ansible_sg.id]

  # Authorizes the controller's public key on all worker nodes
  user_data = <<-EOF
    #!/bin/bash
    mkdir -p /home/ubuntu/.ssh
    echo "${tls_private_key.ansible_sharing_key.public_key_openssh}" >> /home/ubuntu/.ssh/authorized_keys
    chmod 700 /home/ubuntu/.ssh
    chmod 600 /home/ubuntu/.ssh/authorized_keys
    chown -R ubuntu:ubuntu /home/ubuntu/.ssh
  EOF

  tags = {
    Name = "Ansible-Node-${count.index + 1}"
  }
}

# Outputs to grab IPs easily
output "controller_public_ip" {
  value       = aws_instance.controller.public_ip
  description = "SSH into this IP to access your controller"
}

output "node_private_ips" {
  value       = aws_instance.nodes[*].private_ip
  description = "Add these private IPs to your Ansible inventory layout on the controller"
}



