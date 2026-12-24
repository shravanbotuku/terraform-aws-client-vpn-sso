output "state_bucket_name" {
  description = "State bucket. Save it as the repository secret TF_STATE_BUCKET_DEV and as the TF_STATE_BUCKET secret of the GitHub environment, and use it in terraform init of every other root."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arn" {
  description = "Role for plans. Save it as the repository secret AWS_PLAN_ROLE_ARN_DEV."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role for apply and destroy. Save it as the AWS_APPLY_ROLE_ARN secret of the GitHub environment."
  value       = aws_iam_role.apply.arn
}
