terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
  required_version = ">= 1.5.0"
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# ─────────────────────────────────────────────
# VPC & Subnet
# ─────────────────────────────────────────────
resource "google_compute_network" "android_dev" {
  name                    = "android-dev-network"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "android_dev" {
  name          = "android-dev-subnet"
  ip_cidr_range = "10.10.0.0/24"
  region        = var.region
  network       = google_compute_network.android_dev.id
}

# ─────────────────────────────────────────────
# Firewall Rules
# ─────────────────────────────────────────────
resource "google_compute_firewall" "allow_ssh" {
  name    = "android-dev-allow-ssh"
  network = google_compute_network.android_dev.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = var.allowed_ssh_cidr
  target_tags   = ["android-dev"]

  description = "Allow SSH access to Android Dev VM"
}

resource "google_compute_firewall" "allow_internal" {
  name    = "android-dev-allow-internal"
  network = google_compute_network.android_dev.name

  allow { protocol = "tcp"; ports = ["0-65535"] }
  allow { protocol = "udp"; ports = ["0-65535"] }
  allow { protocol = "icmp" }

  source_ranges = ["10.10.0.0/24"]
}

# ─────────────────────────────────────────────
# Static External IP
# ─────────────────────────────────────────────
resource "google_compute_address" "android_dev" {
  name   = "android-dev-static-ip"
  region = var.region
}

# ─────────────────────────────────────────────
# Service Account (least privilege)
# ─────────────────────────────────────────────
resource "google_service_account" "android_dev" {
  account_id   = "android-dev-vm-sa"
  display_name = "Android Dev VM Service Account"
}

resource "google_project_iam_member" "logging" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.android_dev.email}"
}

resource "google_project_iam_member" "monitoring" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.android_dev.email}"
}

# ─────────────────────────────────────────────
# VM Instance
# ─────────────────────────────────────────────
resource "google_compute_instance" "android_dev" {
  name         = "android-dev-vm"
  machine_type = var.machine_type
  zone         = var.zone

  tags = ["android-dev"]

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 200   # GB — Android SDK + Emulator-Images brauchen Platz
      type  = "pd-ssd"
    }
  }

  # KVM/Nested Virtualisation — für Android AVD Emulator erforderlich
  advanced_machine_features {
    enable_nested_virtualization = true
  }

  # Intel Cascade Lake oder neuer für nested virtualization
  min_cpu_platform = "Intel Cascade Lake"

  network_interface {
    subnetwork = google_compute_subnetwork.android_dev.id
    access_config {
      nat_ip = google_compute_address.android_dev.address
    }
  }

  metadata = {
    ssh-keys               = "${var.ssh_username}:${file(var.ssh_public_key_path)}"
    startup-script         = file("${path.module}/scripts/setup.sh")
    block-project-ssh-keys = "true"
    # Weitergabe des SSH-Keys an das Setup-Script via Metadaten
    dev-username           = var.ssh_username
  }

  service_account {
    email  = google_service_account.android_dev.email
    scopes = ["cloud-platform"]
  }

  scheduling {
    preemptible         = var.use_spot_instance
    automatic_restart   = !var.use_spot_instance
    on_host_maintenance = var.use_spot_instance ? "TERMINATE" : "MIGRATE"
  }

  labels = {
    environment = "development"
    purpose     = "android-dev"
    managed-by  = "terraform"
  }

  # Warte bis Setup-Script abgeschlossen ist
  metadata_startup_script = null  # wird über metadata gesetzt
}
