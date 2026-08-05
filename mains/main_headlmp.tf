terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    local = {
      source = "hashicorp/local"
    }

    null = {
      source = "hashicorp/null"
    }
  }
}




provider "aws" {
  region = "ap-south-1"
}

# CHANGE THESE VALUES
variable "key_name" {
  default = "ansible"
}

variable "ami_id" {
  # Ubuntu 24.04 LTS in ap-south-1
  default = "ami-0f58b397bc5c1f2e8"
}

# VPC
resource "aws_vpc" "k8s" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "k8s-vpc"
  }
}

resource "aws_internet_gateway" "k8s" {
  vpc_id = aws_vpc.k8s.id
}

resource "aws_subnet" "k8s" {
  vpc_id                  = aws_vpc.k8s.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = true

  tags = {
    Name = "k8s-subnet"
  }
}

resource "aws_route_table" "k8s" {
  vpc_id = aws_vpc.k8s.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.k8s.id
  }
}

resource "aws_route_table_association" "k8s" {
  subnet_id      = aws_subnet.k8s.id
  route_table_id = aws_route_table.k8s.id
}

# ALLOW EVERYTHING FROM EVERYWHERE
resource "aws_security_group" "k8s" {
  name        = "k8s-all-open"
  description = "Allow all traffic"
  vpc_id      = aws_vpc.k8s.id

  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    ipv6_cidr_blocks = ["::/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    ipv6_cidr_blocks = ["::/0"]
  }

  tags = {
    Name = "k8s-all-open"
  }
}


locals {
  userdata = <<-EOF
#!/bin/bash
set -eux

hostnamectl set-hostname $(hostname)

apt update -y
apt upgrade -y

swapoff -a
sed -i '/ swap / s/^/#/' /etc/fstab

cat <<EOT >/etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOT

modprobe overlay
modprobe br_netfilter

cat <<EOT >/etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables=1
net.bridge.bridge-nf-call-ip6tables=1
net.ipv4.ip_forward=1
EOT

sysctl --system

apt install -y containerd conntrack apt-transport-https ca-certificates curl gpg

mkdir -p /etc/containerd
containerd config default >/etc/containerd/config.toml

sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml

systemctl restart containerd
systemctl enable containerd

mkdir -p /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.31/deb/Release.key \
| gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.31/deb/ /" \
>/etc/apt/sources.list.d/kubernetes.list

apt update

apt install -y kubelet kubeadm kubectl

apt-mark hold kubelet kubeadm kubectl

systemctl enable kubelet

echo "Kubernetes prerequisites installed successfully"
EOF
}




resource "aws_instance" "master" {
  ami                         = var.ami_id
  instance_type               = "t3.small"
  key_name                    = var.key_name
  subnet_id                   = aws_subnet.k8s.id
  vpc_security_group_ids      = [aws_security_group.k8s.id]
  associate_public_ip_address = true

  user_data = local.userdata
  root_block_device {
  volume_size = 30
  volume_type = "gp3"
}

  tags = {
    Name = "k8s-master"
  }
}

resource "aws_instance" "worker1" {
  ami                         = var.ami_id
  instance_type               = "t3.small"
  key_name                    = var.key_name
  subnet_id                   = aws_subnet.k8s.id
  vpc_security_group_ids      = [aws_security_group.k8s.id]
  associate_public_ip_address = true

  user_data = local.userdata

  root_block_device {
  volume_size = 30
  volume_type = "gp3"
}

  tags = {
    Name = "k8s-worker-1"
  }
}

resource "aws_instance" "worker2" {
  ami                         = var.ami_id
  instance_type               = "t3.small"
  key_name                    = var.key_name
  subnet_id                   = aws_subnet.k8s.id
  vpc_security_group_ids      = [aws_security_group.k8s.id]
  associate_public_ip_address = true

  user_data = local.userdata

  root_block_device {
  volume_size = 30
  volume_type = "gp3"
}

  tags = {
    Name = "k8s-worker-2"
  }
}



output "master_ip" {
  value = aws_instance.master.public_ip
}

output "worker1_ip" {
  value = aws_instance.worker1.public_ip
}

output "worker2_ip" {
  value = aws_instance.worker2.public_ip
}

