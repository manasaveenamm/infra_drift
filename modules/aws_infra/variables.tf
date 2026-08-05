variable "environment" {
  type        = string
  description = "Deployment environment (e.g., dev, prod)"
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR block for the VPC"
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type        = string
  description = "CIDR block for the public subnet"
  default     = "10.0.1.0/24"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type"
  default     = "t3.micro"
}

variable "key_name" {
  type        = string
  description = "Name of existing EC2 Key Pair"
  default     = "mykp"
}

variable "allowed_ssh_cidr" {
  type        = string
  description = "Allowed CIDR block for SSH ingress (avoid 0.0.0.0/0 in production)"
  default     = "0.0.0.0/0"
}

variable "tags" {
  type        = map(string)
  description = "Mandatory resource tags"
}