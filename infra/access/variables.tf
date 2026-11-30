variable "region" {
  description = "The one region the operator may create EC2 things in."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use. null = the default credential chain (AWS_PROFILE=gt, i.e. gt71)."
  type        = string
  default     = null
}

variable "operator_name" {
  description = "IAM user name for day-to-day lab work. Later also the Linux user name on the server (SSM Run As)."
  type        = string
  default     = "sre-lab-operator"
}

variable "allowed_instance_types" {
  description = "Cost guard: the only EC2 sizes the operator may launch."
  type        = list(string)
  default     = ["t3.micro", "t3.small", "t3.medium"]
}

variable "admin_private_tags" {
  description = "Tags on the admin user (gt71) that must not be in a public repo, e.g. the access-key description tag (key = access key ID). Set in the git-ignored terraform.tfvars."
  type        = map(string)
  default     = {}
}
