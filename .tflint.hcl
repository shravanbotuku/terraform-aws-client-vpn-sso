# tflint settings for all Terraform code. Run from the repository root:
#   tflint --init --config "$PWD/.tflint.hcl"
#   tflint --recursive --config "$PWD/.tflint.hcl"
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "all"
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

# Roots with several concerns name files by topic (for example state_bucket.tf),
# which reads better than one large main.tf.
rule "terraform_standard_module_structure" {
  enabled = false
}
