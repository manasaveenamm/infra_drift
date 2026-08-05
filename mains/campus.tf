# ------------------------------------------------------------------------------
# 1. PROVIDER CONFIGURATION
# ------------------------------------------------------------------------------
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }
}

provider "aws" {
  region = "ap-south-1" # AWS Mumbai Region
}

# ------------------------------------------------------------------------------
# 2. NETWORK INFRASTRUCTURE (VPC, Subnet, Internet Gateway, Route Table)
# ------------------------------------------------------------------------------
resource "aws_vpc" "devops_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "devops-cicd-vpc"
  }
}

resource "aws_internet_gateway" "devops_igw" {
  vpc_id = aws_vpc.devops_vpc.id

  tags = {
    Name = "devops-cicd-igw"
  }
}

resource "aws_subnet" "devops_public_subnet" {
  vpc_id                  = aws_vpc.devops_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "ap-south-1a"
  map_public_ip_on_launch = true

  tags = {
    Name = "devops-cicd-subnet"
  }
}

resource "aws_route_table" "devops_route_table" {
  vpc_id = aws_vpc.devops_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.devops_igw.id
  }

  tags = {
    Name = "devops-cicd-rt"
  }
}

resource "aws_route_table_association" "devops_rta" {
  subnet_id      = aws_subnet.devops_public_subnet.id
  route_table_id = aws_route_table.devops_route_table.id
}

# ------------------------------------------------------------------------------
# 3. SECURITY GROUP (SSH, HTTP, Jenkins / Application Ports)
# ------------------------------------------------------------------------------
resource "aws_security_group" "devops_sg" {
  name        = "devops-cicd-sg"
  description = "Allow SSH, HTTP, and Jenkins ports"
  vpc_id      = aws_vpc.devops_vpc.id

  # Inbound: SSH Access
  ingress {
    description = "SSH Access"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Change to your specific public IP for better security
  }

  # Inbound: Jenkins Dashboard Access
  ingress {
    description = "Jenkins Web UI"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Inbound: HTTP App Access
  ingress {
    description = "Application HTTP traffic"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Outbound: Unlimited traffic to download packages and access AWS services
  egress {
    from_port   = 0
    to_port     = 0
    protocol    ="-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "devops-cicd-sg"
  }
}

# ------------------------------------------------------------------------------
# 4. IAM ROLE & INSTANCE PROFILE (For Passwordless ECR Access)
# ------------------------------------------------------------------------------
resource "aws_iam_role" "ec2_devops_role" {
  name = "EC2-DevOps-Pipeline-Role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

# Attach ECR PowerUser permissions to Jenkins host
resource "aws_iam_role_policy_attachment" "ecr_access" {
  role       = aws_iam_role.ec2_devops_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
}

# Attach CloudWatch log streaming permissions
resource "aws_iam_role_policy_attachment" "cloudwatch_access" {
  role       = aws_iam_role.ec2_devops_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# Create Instance Profile to bind to EC2
resource "aws_iam_instance_profile" "devops_instance_profile" {
  name = "EC2-DevOps-Instance-Profile"
  role = aws_iam_role.ec2_devops_role.name
}

# ------------------------------------------------------------------------------
# 5. AMAZON ECR REPOSITORY
# ------------------------------------------------------------------------------
resource "aws_ecr_repository" "app_repo" {
  name                 = "spring-app"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name = "spring-app-repo"
  }
}

# ------------------------------------------------------------------------------
# 6. DYNAMIC UBUNTU 24.04 LTS AMI DATA SOURCE
# ------------------------------------------------------------------------------
data "aws_ami" "ubuntu_24_04" {
  most_recent = true
  owners      = ["099720109477"] # Canonical's official AWS Account ID

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ------------------------------------------------------------------------------
# 7. EC2 INSTANCE (DevOps Host)
# ------------------------------------------------------------------------------

resource "aws_instance" "devops_server" {
  ami           = data.aws_ami.ubuntu_24_04.id
  instance_type = "t3.small"
  key_name      = "mykp"

  tags = {
    Name = "DevOps-Test"
  }
}
# ------------------------------------------------------------------------------
# 8. OUTPUTS
# ------------------------------------------------------------------------------
output "ec2_public_ip" {
  description = "Public IP address of the EC2 instance"
  value       = aws_instance.devops_server.public_ip
}

output "jenkins_url" {
  description = "URL to access Jenkins Dashboard"
  value       = "http://${aws_instance.devops_server.public_ip}:8080"
}

output "ecr_repository_url" {
  description = "URL of the created ECR Repository"
  value       = aws_ecr_repository.app_repo.repository_url
}