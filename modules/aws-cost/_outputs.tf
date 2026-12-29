output "iam_user_name" {
  description = "IAM user the cost exporter authenticates as"
  value       = aws_iam_user.aws_cost_exporter.name
}

output "iam_policy_arn" {
  description = "Managed policy attached to the cost exporter user"
  value       = aws_iam_policy.aws_cost_read.arn
}

output "access_key_id" {
  description = "Access key id for the cost exporter"
  value       = aws_iam_access_key.aws_cost_exporter.id
}

output "secret_access_key" {
  description = "Secret access key for the cost exporter; store it only in the Vaultwarden Cost exporter item's aws-secret-access-key field"
  value       = aws_iam_access_key.aws_cost_exporter.secret
  sensitive   = true
}
