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
  region = var.aws_region
}

# Unique suffix for S3 bucket names
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# -----------------------------------------------------------------------------
# 1. S3 BUCKETS (Access Logs + Main Document Bucket)
# -----------------------------------------------------------------------------

# Access Logging Bucket
resource "aws_s3_bucket" "logs_bucket" {
  bucket        = "doc-exchange-logs-${random_string.suffix.result}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "logs_public_block" {
  bucket                  = aws_s3_bucket.logs_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs_encryption" {
  bucket = aws_s3_bucket.logs_bucket.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Primary Secure Document Exchange S3 Bucket
resource "aws_s3_bucket" "doc_bucket" {
  bucket        = "secure-doc-exchange-${random_string.suffix.result}"
  force_destroy = true
}

# Block all public access
resource "aws_s3_bucket_public_access_block" "doc_bucket_public_block" {
  bucket                  = aws_s3_bucket.doc_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 Versioning
resource "aws_s3_bucket_versioning" "doc_bucket_versioning" {
  bucket = aws_s3_bucket.doc_bucket.id
  versioning_configuration {
    status = "Enabled"
  }
}

# S3 Server Side Encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "doc_bucket_encryption" {
  bucket = aws_s3_bucket.doc_bucket.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# S3 Server Access Logging
resource "aws_s3_bucket_logging" "doc_bucket_logging" {
  bucket        = aws_s3_bucket.doc_bucket.id
  target_bucket = aws_s3_bucket.logs_bucket.id
  target_prefix = "s3-access-logs/"
}

# Lifecycle Management for Document Classifications
resource "aws_s3_bucket_lifecycle_configuration" "doc_bucket_lifecycle" {
  bucket = aws_s3_bucket.doc_bucket.id

  # Public Documents: Expire in 30 days
  rule {
    id     = "public-documents-lifecycle"
    status = "Enabled"
    filter {
      prefix = "public/"
    }
    expiration {
      days = 30
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
  }

  # Internal Documents: Expire in 90 days
  rule {
    id     = "internal-documents-lifecycle"
    status = "Enabled"
    filter {
      prefix = "internal/"
    }
    expiration {
      days = 90
    }
    noncurrent_version_expiration {
      noncurrent_days = 14
    }
  }

  # Confidential Documents: Expire in 180 days
  rule {
    id     = "confidential-documents-lifecycle"
    status = "Enabled"
    filter {
      prefix = "confidential/"
    }
    expiration {
      days = 180
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  # Highly Confidential Documents: Expire in 365 days
  rule {
    id     = "highly-confidential-documents-lifecycle"
    status = "Enabled"
    filter {
      prefix = "highly-confidential/"
    }
    expiration {
      days = 365
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  # Quarantine documents: Expire in 7 days
  rule {
    id     = "quarantine-documents-lifecycle"
    status = "Enabled"
    filter {
      prefix = "quarantine/"
    }
    expiration {
      days = 7
    }
  }
}

# Mandatory S3 Bucket Policy: Enforce Secure Transport (HTTPS) & SSE
resource "aws_s3_bucket_policy" "doc_bucket_policy" {
  bucket = aws_s3_bucket.doc_bucket.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonSSLRequests"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.doc_bucket.arn,
          "${aws_s3_bucket.doc_bucket.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        Sid       = "DenyUnencryptedUploads"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.doc_bucket.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption" = "AES256"
          }
        }
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# 2. DYNAMODB AUDIT TABLE
# -----------------------------------------------------------------------------

resource "aws_dynamodb_table" "audit_table" {
  name         = "DocumentExchangeAuditLogs"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "DocumentID"
  range_key    = "Timestamp"

  attribute {
    name = "DocumentID"
    type = "S"
  }

  attribute {
    name = "Timestamp"
    type = "S"
  }

  point_in_time_recovery {
    enabled = false
  }

  tags = {
    Environment = var.environment
    Project     = "SecureDocumentExchange"
  }
}

# -----------------------------------------------------------------------------
# 3. IAM ROLE & INSTANCE PROFILE
# -----------------------------------------------------------------------------

resource "aws_iam_role" "ec2_role" {
  name = "DocExchangeEC2Role"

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

resource "aws_iam_policy" "doc_exchange_policy" {
  name        = "DocExchangeAccessPolicy"
  description = "Allows full access to Document S3 bucket and DynamoDB Audit table"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetObjectVersion",
          "s3:PutObjectTagging",
          "s3:GetObjectTagging"
        ]
        Resource = [
          aws_s3_bucket.doc_bucket.arn,
          "${aws_s3_bucket.doc_bucket.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:Query",
          "dynamodb:Scan"
        ]
        Resource = aws_dynamodb_table.audit_table.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "attach_doc_policy" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = aws_iam_policy.doc_exchange_policy.arn
}

resource "aws_iam_instance_profile" "ec2_instance_profile" {
  name = "DocExchangeEC2InstanceProfile"
  role = aws_iam_role.ec2_role.name
}

# -----------------------------------------------------------------------------
# 4. NETWORK & SECURITY GROUP
# -----------------------------------------------------------------------------

# Fetch default VPC
data "aws_vpc" "default" {
  default = true
}

resource "aws_security_group" "app_sg" {
  name        = "doc-exchange-app-sg"
  description = "Allow SSH and HTTP traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH Access"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP Web App Access"
    from_port   = 5000
    to_port     = 5000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "doc-exchange-sg"
  }
}

# Fetch Amazon Linux 2023 AMI
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# -----------------------------------------------------------------------------
# 5. EC2 INSTANCE (App & CLI Server)
# -----------------------------------------------------------------------------

resource "aws_instance" "app_server" {
  ami                  = data.aws_ami.amazon_linux_2023.id
  instance_type        = "t3.micro"
  availability_zone    = var.availability_zone
  key_name             = var.key_name
  iam_instance_profile = aws_iam_instance_profile.ec2_instance_profile.name
  vpc_security_group_ids = [aws_security_group.app_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              dnf update -y
              dnf install -y python3 python3-pip git
              pip3 install flask boto3 python-dotenv
              EOF

  tags = {
    Name = "DocExchange-AppServer"
  }
}

