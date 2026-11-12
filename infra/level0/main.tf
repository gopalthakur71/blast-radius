# Level 0: one EC2 instance in the default VPC, reachable only from your IP.

# --- Network: use the default VPC that every AWS account has -----------------

data "aws_vpc" "default" {
  default = true
}

# --- AMI: latest Amazon Linux 2023, looked up through AWS's public SSM parameter --

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# --- Security group: the instance's firewall --------------------------------

resource "aws_security_group" "web" {
  name        = "sre-lab-web"
  description = "SRE lab: SSH and app from my IP only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.web.id
  description       = "SSH from my IP"
  cidr_ipv4         = var.my_ip
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id = aws_security_group.web.id
  description       = "Web app from my IP"
  cidr_ipv4         = var.my_ip
  ip_protocol       = "tcp"
  from_port         = var.app_port
  to_port           = var.app_port
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.web.id
  description       = "All outbound (package installs, pip)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- IAM: an instance role so SSM Session Manager works (your no-SSH backup way in) --

resource "aws_iam_role" "web" {
  name = "sre-lab-web"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "web" {
  name = "sre-lab-web"
  role = aws_iam_role.web.name
}

# --- SSH key -----------------------------------------------------------------

resource "aws_key_pair" "lab" {
  key_name   = "sre-lab"
  public_key = file(pathexpand(var.public_key_path))
}

# --- The instance ------------------------------------------------------------

resource "aws_instance" "web" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.instance_type
  key_name                    = aws_key_pair.lab.key_name
  vpc_security_group_ids      = [aws_security_group.web.id]
  iam_instance_profile        = aws_iam_instance_profile.web.name
  associate_public_ip_address = true

  # IMDSv2 only: the safer instance metadata mode.
  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  # No user_data on purpose: in Level 0 you set the server up by hand.
  # Level 1 automates the same steps with Ansible.

  tags = {
    Name = "sre-lab-web"
  }

  lifecycle {
    # A new AMI shouldn't replace your instance mid-exercise.
    ignore_changes = [ami]
  }
}
