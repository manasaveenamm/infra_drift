
# --- NETWORK CONFIGURATION ---

resource "aws_vpc" "medsecure_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = { Name = "medsecure-vpc" }
}

resource "aws_subnet" "public_subnet" {
  vpc_id                  = aws_vpc.medsecure_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "ap-south-1a"
  map_public_ip_on_launch = true
  tags = { Name = "medsecure-public-subnet" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.medsecure_vpc.id
  tags   = { Name = "medsecure-igw" }
}

resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.medsecure_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "medsecure-public-rt" }
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public_subnet.id
  route_table_id = aws_route_table.public_rt.id
}

# --- SECURITY GROUPS ---

resource "aws_security_group" "k8s_sg" {
  name        = "medsecure-k8s-sg"
  description = "Network rules for Kubernetes Cluster"
  vpc_id      = aws_vpc.medsecure_vpc.id

  # Inbound SSH
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Internal cluster traffic (All protocols between nodes)
  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  # Kubernetes API Server (From external admin machine)
  ingress {
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Outbound Rule
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "medsecure-k8s-sg" }
}

# --- EC2 INSTANCES ---

# Query standard Ubuntu 22.04 LTS AMI
data "aws_ami" "ubuntu" {
  most_recent = true
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  owners = ["099720109477"] # Canonical
}

resource "aws_instance" "master" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "c7i-flex.large" # 2 vCPU, 4GB RAM - Perfect for Master Node
  key_name               = "mykp"
  associate_public_ip_address = true
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.k8s_sg.id]

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  tags = { Name = "k8s-master" }
}

resource "aws_instance" "workers" {
  count                  = 2
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.small" # 2 vCPU, 2GB RAM
  key_name               = "mykp"
  associate_public_ip_address = true
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.k8s_sg.id]

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  tags = { Name = "k8s-worker-${count.index + 1}" }
}

# --- OUTPUTS ---

output "master_public_ip" {
  value = aws_instance.master.public_ip
}

output "worker_public_ips" {
  value = aws_instance.workers[*].public_ip
}
