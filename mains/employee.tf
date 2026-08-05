    
# --- Random suffix for unique S3 bucket name ---
resource "random_id" "suffix" {
  byte_length = 4
}

# --- VPC & Networking ---
resource "aws_vpc" "access_mgmt_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "access-mgmt-vpc"
    Environment = "Lab"
  }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.access_mgmt_vpc.id

  tags = {
    Name = "access-mgmt-igw"
  }
}

resource "aws_subnet" "public_subnet" {
  vpc_id                  = aws_vpc.access_mgmt_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "ap-south-1a"
  map_public_ip_on_launch = true

  tags = {
    Name = "access-mgmt-public-subnet-1a"
  }
}

resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.access_mgmt_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "access-mgmt-public-rt"
  }
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public_subnet.id
  route_table_id = aws_route_table.public_rt.id
}

# --- Security Group ---
resource "aws_security_group" "lab_sg" {
  name        = "access-mgmt-sg"
  description = "Allow SSH and Jenkins traffic"
  vpc_id      = aws_vpc.access_mgmt_vpc.id

  # SSH Access
  ingress {
    description = "SSH from anywhere (Lab use only)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Jenkins Web Interface
  ingress {
    description = "Jenkins HTTP"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Internal Communication between nodes
  ingress {
    description = "Internal VPC Communication"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["10.0.0.0/16"]
  }

  # Outbound Rule
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "access-mgmt-sg"
  }
}

# --- S3 Audit Bucket ---
resource "aws_s3_bucket" "audit_bucket" {
  bucket        = "access-mgmt-audit-logs-${random_id.suffix.hex}"
  force_destroy = true

  tags = {
    Name = "Audit Trail Bucket"
  }
}

resource "aws_s3_bucket_public_access_block" "audit_bucket_pab" {
  bucket = aws_s3_bucket.audit_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# --- SNS Topic ---
resource "aws_sns_topic" "access_notifications" {
  name = "employee-access-notifications"
}

# --- IAM Role for Control Node (S3 & SNS Permissions) ---
resource "aws_iam_policy" "control_node_policy" {
  name        = "ansible_s3_sns_policy"
  description = "Allows Ansible to upload reports to S3 and publish to SNS"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.audit_bucket.arn,
          "${aws_s3_bucket.audit_bucket.arn}/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = aws_sns_topic.access_notifications.arn
      }
    ]
  })
}

# --- AMI Lookup (Ubuntu 22.04 LTS in ap-south-1) ---
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# --- EC2 Control Node (Ansible + Jenkins) ---
resource "aws_instance" "control_node" {
  ami                  = data.aws_ami.ubuntu.id
  instance_type        = "t3.micro" # Free-tier eligible
  key_name             = "mykp"
  subnet_id            = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.lab_sg.id]
  iam_instance_profile = aws_iam_instance_profile.control_node_profile.name

  user_data = <<-EOF
              #!/bin/bash
              apt-get update -y
              apt-get install -y python3 python3-pip git unzip
              EOF

  tags = {
    Name = "Ansible-Jenkins-Control-Node"
    Role = "ControlNode"
  }
}

# --- EC2 Target Instance 01 ---
resource "aws_instance" "target_node_1" {
  ami                  = data.aws_ami.ubuntu.id
  instance_type        = "t3.micro" # Free-tier eligible
  key_name             = "mykp"
  subnet_id            = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.lab_sg.id]

  tags = {
    Name = "Target-EC2-Server-01"
    Role = "TargetServer"
  }
}

# --- Outputs ---
output "control_node_public_ip" {
  description = "Public IP of Ansible/Jenkins Control Node"
  value       = aws_instance.control_node.public_ip
}

output "target_node_1_public_ip" {
  description = "Public IP of Target EC2 Server"
  value       = aws_instance.target_node_1.public_ip
}

output "target_node_1_private_ip" {
  description = "Private IP of Target EC2 Server"
  value       = aws_instance.target_node_1.private_ip
}

output "s3_audit_bucket_name" {
  description = "S3 Bucket Name for Audit Reports"
  value       = aws_s3_bucket.audit_bucket.id
}

output "sns_topic_arn" {
  description = "SNS Topic ARN for Notifications"
  value       = aws_sns_topic.access_notifications.arn
}

