terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = "ap-south-1"
}

# -----------------------------------------------------------------------------
# Random suffix for unique S3 bucket naming
# -----------------------------------------------------------------------------
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# -----------------------------------------------------------------------------
# S3 Bucket (Certificates, DB Backups) - Versioned, Encrypted, Private
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "dr_storage" {
  bucket        = "cert-portal-dr-storage-${random_id.bucket_suffix.hex}"
  force_destroy = true

  tags = {
    Name        = "CertPortal-DR-Bucket"
    Environment = "Lab"
  }
}

resource "aws_s3_bucket_versioning" "dr_storage_versioning" {
  bucket = aws_s3_bucket.dr_storage.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "dr_storage_crypto" {
  bucket = aws_s3_bucket.dr_storage.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "dr_storage_block" {
  bucket = aws_s3_bucket.dr_storage.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "dr_storage_lifecycle" {
  bucket = aws_s3_bucket.dr_storage.id

  rule {
    id     = "backup-retention-policy"
    status = "Enabled"

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

# -----------------------------------------------------------------------------
# IAM Role for EC2 to interact with S3 securely
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ec2_s3_role" {
  name = "cert_portal_ec2_s3_role"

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

resource "aws_iam_role_policy" "s3_access_policy" {
  name = "cert_portal_s3_access_policy"
  role = aws_iam_role.ec2_s3_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:DeleteObject"
        ]
        Resource = [
          aws_s3_bucket.dr_storage.arn,
          "${aws_s3_bucket.dr_storage.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:CreateSnapshot",
          "ec2:DescribeSnapshots"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_s3_profile" {
  name = "cert_portal_ec2_s3_profile"
  role = aws_iam_role.ec2_s3_role.name
}

# -----------------------------------------------------------------------------
# Default VPC & Security Group
# -----------------------------------------------------------------------------
data "aws_vpc" "default" {
  default = true
}

resource "aws_security_group" "portal_sg" {
  name        = "cert-portal-sg"
  description = "Security group for Certificate Portal EC2 instance"
  vpc_id      = data.aws_vpc.default.id

  # SSH Access
  ingress {
    description = "SSH from anywhere (Lab testing)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Web HTTP Access
  ingress {
    description = "HTTP Web Traffic"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Outbound Traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "cert-portal-sg"
  }
}

# -----------------------------------------------------------------------------
# EC2 Instance (Amazon Linux 2023 - Free Tier)
# -----------------------------------------------------------------------------
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_instance" "cert_portal_ec2" {
  ami                  = data.aws_ami.amazon_linux_2023.id
  instance_type        = "t3.micro" # Free Tier eligible in ap-south-1
  key_name             = "mykp"
  security_groups      = [aws_security_group.portal_sg.name]
  iam_instance_profile = aws_iam_instance_profile.ec2_s3_profile.name

  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name        = "CertPortal-Primary-EC2"
    Environment = "Lab"
  }
}

# -----------------------------------------------------------------------------
# Terraform Outputs
# -----------------------------------------------------------------------------
output "ec2_public_ip" {
  description = "Public IP address of the EC2 instance"
  value       = aws_instance.cert_portal_ec2.public_ip
}

output "ec2_instance_id" {
  description = "Instance ID of the primary EC2 instance"
  value       = aws_instance.cert_portal_ec2.id
}

output "s3_bucket_name" {
  description = "Name of the created DR S3 Bucket"
  value       = aws_s3_bucket.dr_storage.id
}