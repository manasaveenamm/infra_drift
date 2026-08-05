# main.tf
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "ap-south-1" # Mumbai Region
}

# 1. Create a simple VPC
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "devops-vpc" }
}

# 2. Create a Public Subnet
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = true
  availability_zone       = "ap-south-1a"
  tags                    = { Name = "devops-public-subnet" }
}

# 3. Internet Gateway
resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "devops-igw" }
}

# 4. Route Table
resource "aws_route_table" "rt" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.gw.id
  }
}

resource "aws_route_table_association" "a" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.rt.id
}

# 5. Security Group allowing SSH, Jenkins (8080), Frontend (30007), and Cluster talk
resource "aws_security_group" "devops_sg" {
  name        = "devops-sg"
  description = "Allow inbound traffic for case study"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # For production, restrict to your IP
  }

  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Jenkins UI
  }

  ingress {
    from_port   = 30007
    to_port     = 30007
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # K8s Frontend NodePort
  }

  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true          # Allow servers to talk internally freely
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# 6. Jenkins Master Instance
resource "aws_instance" "jenkins_master" {
  ami           = "ami-01a00762f46d584a1" # Ubuntu 24.04 LTS AMI in ap-south-1
  instance_type = "t3.micro"             # Free Tier Eligible
  key_name      = "mykp"                 # Your existing keypair
  subnet_id     = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.devops_sg.id]

  tags = { Name = "Jenkins-Ansible-Master" }
}

# 7. Kubernetes Node Instance
resource "aws_instance" "k8s_node" {
  ami           = "ami-01a00762f46d584a1" 
  instance_type = "t3.micro"             
  key_name      = "mykp"                 
  subnet_id     = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.devops_sg.id]

  tags = { Name = "K8s-Target-Node" }
}

output "jenkins_public_ip" { value = aws_instance.jenkins_master.public_ip }
output "k8s_public_ip" { value = aws_instance.k8s_node.public_ip }