variable "region" {
  description = "AWS region for the provider. Budgets are global, but the provider still needs one."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use. null = the default credential chain."
  type        = string
  default     = null
}

variable "budget_email" {
  description = "Email that receives AWS Budgets alerts."
  type        = string
}

variable "budget_limit_usd" {
  description = "Monthly cost budget for the whole account, in USD."
  type        = string
  default     = "10"
}
