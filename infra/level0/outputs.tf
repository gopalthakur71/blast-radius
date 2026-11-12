output "instance_id" {
  value = aws_instance.web.id
}

output "public_ip" {
  description = "Changes if the instance is stopped and started (no Elastic IP in Level 0)."
  value       = aws_instance.web.public_ip
}

output "app_url" {
  value = "http://${aws_instance.web.public_ip}:${var.app_port}"
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/sre-lab ec2-user@${aws_instance.web.public_ip}"
}

output "ssm_command" {
  description = "Backup way in that doesn't need SSH or port 22. Requires the Session Manager plugin."
  value       = "aws ssm start-session --target ${aws_instance.web.id}"
}
