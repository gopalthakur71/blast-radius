# Level 1: Terraform writes the Ansible inventory, so the IP never has to be copied by hand.
#
# templatefile() fills ${public_ip} in inventory.tftpl with the new server's IP.
# local_file saves the result on your laptop. Because it depends on the instance's IP,
# a new server means a new file on the next apply, and `terraform destroy` deletes it.

resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../../ansible/inventory.ini"
  content = templatefile("${path.module}/inventory.tftpl", {
    public_ip = aws_instance.web.public_ip
  })
  file_permission = "0644"
}
