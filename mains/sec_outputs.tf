output "ec2_public_ip" {
  description = "Public IP address of the App EC2 instance"
  value       = aws_instance.app_server.public_ip
}

output "s3_bucket_name" {
  description = "Primary Secure Document Exchange S3 Bucket Name"
  value       = aws_s3_bucket.doc_bucket.id
}

output "s3_logs_bucket_name" {
  description = "S3 Bucket Name for Access Logging"
  value       = aws_s3_bucket.logs_bucket.id
}

output "dynamodb_table_name" {
  description = "DynamoDB Audit Table Name"
  value       = aws_dynamodb_table.audit_table.name
}

output "ssh_command" {
  description = "Command to SSH into the instance"
  value       = "ssh -i mykp.pem ec2-user@${aws_instance.app_server.public_ip}"
}