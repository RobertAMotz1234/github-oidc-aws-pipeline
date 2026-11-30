# Printed after `terraform apply`. You'll copy these into GitHub.
output "role_arn" {
  description = "Role the GitHub workflow assumes."
  value       = aws_iam_role.deploy.arn
}

output "bucket_name" {
  description = "S3 bucket the workflow deploys to."
  value       = aws_s3_bucket.site.bucket
}
