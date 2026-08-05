terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

provider "aws" {
  region = "ap-south-1" # Mumbai Region
}

# Unique suffix for S3 bucket naming
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# ------------------------------------------------------------------------------
# 1. S3 BUCKET FOR INCIDENT EVIDENCE & REPORTS
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "evidence_bucket" {
  bucket        = "self-healing-app-evidence-${random_string.suffix.result}"
  force_destroy = true

  tags = {
    Project     = "Self-Healing-Web-App"
    Environment = "Lab"
  }
}

# ------------------------------------------------------------------------------
# 2. IAM ROLE FOR EC2 (CloudWatch Agent + S3 Access)
# ------------------------------------------------------------------------------
resource "aws_iam_role" "ec2_role" {
  name = "self_healing_ec2_role"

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

resource "aws_iam_role_policy_attachment" "cw_agent_policy" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_policy" "s3_upload_policy" {
  name        = "SelfHealingS3EvidencePolicy"
  description = "Allows EC2 instance to upload diagnostic evidence to S3"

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
          aws_s3_bucket.evidence_bucket.arn,
          "${aws_s3_bucket.evidence_bucket.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "s3_policy_attach" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = aws_iam_policy.s3_upload_policy.arn
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "self_healing_ec2_profile"
  role = aws_iam_role.ec2_role.name
}

# ------------------------------------------------------------------------------
# 3. SECURITY GROUP
# ------------------------------------------------------------------------------
resource "aws_security_group" "web_sg" {
  name        = "self-healing-app-sg"
  description = "Security group for Self-Healing Web Application"

  ingress {
    description = "HTTP Traffic"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH Access"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Restrict to your IP in production
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "self-healing-app-sg"
  }
}

# ------------------------------------------------------------------------------
# 4. AMI & EC2 INSTANCE (t3.micro, mykp keypair)
# ------------------------------------------------------------------------------
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_instance" "web_app" {
  ami                  = data.aws_ami.amazon_linux_2023.id
  instance_type        = "t3.micro"
  key_name             = "mykp"
  iam_instance_profile = aws_iam_instance_profile.ec2_profile.name
  vpc_security_group_ids = [aws_security_group.web_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              # Update system & install Docker
              dnf update -y
              dnf install -y docker amazon-cloudwatch-agent jq
              systemctl enable --now docker

              # Create application directory
              mkdir -p /opt/webapp
              cd /opt/webapp

              # Write simple web app with health endpoint
              cat << 'APP' > app.py
              from flask import Flask, jsonify
              import sys

              app = Flask(__name__)

              @app.route('/')
              def index():
                  return jsonify({"status": "healthy", "service": "Customer Support Portal"}), 200

              @app.route('/health')
              def health():
                  return jsonify({"status": "UP", "database": "connected"}), 200

              if __name__ == '__main__':
                  app.run(host='0.0.0.0', port=80)
              APP

              # Create Dockerfile
              cat << 'DOCKER' > Dockerfile
              FROM python:3.11-slim
              WORKDIR /app
              RUN pip install flask
              COPY app.py .
              EXPOSE 80
              CMD ["python", "app.py"]
              DOCKER

              # Build and run Docker container
              docker build -t support-portal .
              docker run -d --name app-container --restart unless-stopped -p 80:80 support-portal
              EOF

  tags = {
    Name = "Self-Healing-App-Instance"
  }
}

# ------------------------------------------------------------------------------
# 5. SNS TOPIC FOR INCIDENT NOTIFICATIONS
# ------------------------------------------------------------------------------
resource "aws_sns_topic" "incident_notifications" {
  name = "self-healing-incident-alerts"
}

# ------------------------------------------------------------------------------
# 6. CLOUDWATCH LOG GROUP
# ------------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "app_logs" {
  name              = "/aws/ec2/self-healing-app"
  retention_in_days = 7
}

# ------------------------------------------------------------------------------
# OUTPUTS
# ------------------------------------------------------------------------------
output "instance_public_ip" {
  description = "Public IP address of the Web Instance"
  value       = aws_instance.web_app.public_ip
}

output "health_endpoint_url" {
  description = "URL to check health endpoint"
  value       = "http://${aws_instance.web_app.public_ip}/health"
}

output "s3_evidence_bucket" {
  description = "S3 Bucket for pre-remediation evidence"
  value       = aws_s3_bucket.evidence_bucket.id
}

output "sns_topic_arn" {
  description = "ARN for SNS Incident Notifications"
  value       = aws_sns_topic.incident_notifications.arn
}