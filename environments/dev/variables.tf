variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "key_name" {
  type    = string
  default = "mykp"
}

variable "allowed_ssh_cidr" {
  type    = string
  default = "0.0.0.0/0"
}
