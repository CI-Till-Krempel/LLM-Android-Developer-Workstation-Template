variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "europe-west3"
}

variable "zone" {
  description = "GCP Zone (Cascade Lake für nested virtualization)"
  type        = string
  default     = "europe-west3-c"
}

variable "machine_type" {
  description = "GCP Machine Type (n2-standard-4 empfohlen für Android-Entwicklung)"
  type        = string
  default     = "n2-standard-4"
}

variable "ssh_username" {
  description = "Linux-Benutzername für SSH-Zugriff"
  type        = string
  default     = "devuser"
}

variable "ssh_public_key_path" {
  description = "Pfad zum SSH Public Key (z.B. ~/.ssh/android-dev.pub)"
  type        = string
  default     = "~/.ssh/android-dev.pub"
}

variable "allowed_ssh_cidr" {
  description = "Liste von CIDRs, die SSH-Zugriff erhalten. Schränke das ein!"
  type        = list(string)
  default     = ["0.0.0.0/0"]  # Sicherheitshinweis: In Produktion einschränken!
}

variable "use_spot_instance" {
  description = "Spot/Preemptible Instance nutzen (günstiger, aber kann terminiert werden)"
  type        = bool
  default     = false
}

variable "android_sdk_version" {
  description = "Android SDK Command Line Tools Version"
  type        = string
  default     = "11076708"  # commandlinetools-linux-XXXXXX_latest.zip
}

variable "android_build_tools_version" {
  description = "Android Build Tools Version"
  type        = string
  default     = "34.0.0"
}

variable "android_platform_version" {
  description = "Android Platform Version (API Level)"
  type        = string
  default     = "android-34"
}
