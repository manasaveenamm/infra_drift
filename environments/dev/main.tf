terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Optional: Configure S3 backend after creating the backend bucket
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "dev/terraform.tfstate"
  #   region         = "ap-south-1"
  #   dynamodb_table = "terraform-locks"
  # }
}

provider "aws" {
  region = var.aws_region
}

module "dev_infrastructure" {
  source = "../../modules/aws_infra"

  environment        = var.environment
  vpc_cidr           = "10.0.0.0/16"
  public_subnet_cidr = "10.0.1.0/24"
  instance_type      = var.instance_type
  key_name           = var.key_name
  allowed_ssh_cidr   = var.allowed_ssh_cidr

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
    Project     = "DriftDetectionPlatform"
    Owner       = "DevOpsTeam"
  }
}
