variable "region" {
  description = "AWS region for the lab."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use. null = the default credential chain."
  type        = string
  default     = null
}

variable "my_ip" {
  description = "Your public IP as CIDR (e.g. 203.0.113.7/32). Only this IP can reach SSH and the app."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip, 0))
    error_message = "my_ip must be a CIDR like 203.0.113.7/32."
  }
}

variable "public_key_path" {
  description = "Path to the SSH public key to install on the instance."
  type        = string
  default     = "~/.ssh/sre-lab.pub"
}

variable "instance_type" {
  description = "EC2 instance type. t3.micro = 2 vCPU (burstable), 1 GiB RAM."
  type        = string
  default     = "t3.micro"
}

variable "app_port" {
  description = "Port the web app listens on."
  type        = number
  default     = 8000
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
