output "vm_external_ip" {
  description = "Externe IP-Adresse der Android Dev VM"
  value       = google_compute_address.android_dev.address
}

output "vm_name" {
  description = "Name der VM-Instanz"
  value       = google_compute_instance.android_dev.name
}

output "ssh_command" {
  description = "SSH-Befehl für direkten Zugriff"
  value       = "ssh -i ~/.ssh/android-dev ${var.ssh_username}@${google_compute_address.android_dev.address}"
}

output "mcp_ssh_command" {
  description = "SSH-Befehl für MCP stdio-Verbindung"
  value       = "ssh -i ~/.ssh/android-dev -T ${var.ssh_username}@${google_compute_address.android_dev.address} /home/${var.ssh_username}/mcp/start-mcp.sh"
}

output "setup_log_command" {
  description = "Befehl um Setup-Log zu verfolgen"
  value       = "ssh -i ~/.ssh/android-dev ${var.ssh_username}@${google_compute_address.android_dev.address} 'tail -f /var/log/android-dev-setup.log'"
}

output "service_account_email" {
  description = "E-Mail der Service Account"
  value       = google_service_account.android_dev.email
}

output "mcp_client_config" {
  description = "MCP Client-Konfiguration (für claude_desktop_config.json oder .mcp.json)"
  value = jsonencode({
    mcpServers = {
      "android-dev" = {
        command = "ssh"
        args = [
          "-i", "~/.ssh/android-dev",
          "-T",
          "-o", "StrictHostKeyChecking=no",
          "${var.ssh_username}@${google_compute_address.android_dev.address}",
          "/home/${var.ssh_username}/mcp/start-mcp.sh"
        ]
        env = {}
      }
    }
  })
}
