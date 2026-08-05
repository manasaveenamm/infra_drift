variable "aws_region" {
  description = "AWS Region"
  type        = string
  default     = "ap-south-1"
}

variable "availability_zone" {
  description = "AWS Availability Zone"
  type        = string
  default     = "ap-south-1a"
}

variable "key_name" {
  description = "Existing EC2 Key Pair Name"
  type        = string
  default     = "mykp"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}