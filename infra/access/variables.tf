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
