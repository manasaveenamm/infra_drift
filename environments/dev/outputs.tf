output "ec2_public_ip" {
  description = "Public IP of the deployed EC2 instance"
  value       = module.dev_infrastructure.public_ip
}

output "s3_report_bucket" {
  description = "S3 bucket for storing compliance reports"
  value       = module.dev_infrastructure.s3_bucket_name
}

output "security_group_id" {
  description = "Security group ID for testing manual drift"
  value       = module.dev_infrastructure.security_group_id
}