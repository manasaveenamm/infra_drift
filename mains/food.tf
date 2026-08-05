provider "aws" {
  region = "ap-south-1"
}

resource "aws_security_group" "devops_sg" {
  name        = "food-delivery-pipeline-sg"
  description = "Allow inbound traffic for Jenkins, App, and SSH"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Jenkins UI"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Food Delivery App Service NodePort"
    from_port   = 30001
    to_port     = 30001
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "control_plane" {
  ami                    = "ami-0b910d1016287a5e7" # Ubuntu 22.04 LTS in ap-south-1
  instance_type          = "t3.micro"             # Minimum 2 vCPUs and 4GB RAM required for Jenkins + Minikube
  key_name               = "mykp"
  vpc_security_group_ids = [aws_security_group.devops_sg.id]

  root_block_device {
    volume_size = 25 # Ensure enough space for Docker layers and Minikube
  }

  tags = {
    Name = "DevOps-Case-Study-ControlPlane"
  }
}

output "instance_public_ip" {
  value = aws_instance.control_plane.public_ip
}