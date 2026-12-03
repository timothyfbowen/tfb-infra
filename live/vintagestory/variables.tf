variable "project_id" {
  type = string
}

variable "region" {
  description = "Close to the players (US East Coast)."
  type        = string
  default     = "us-east4"
}

# Also typed out in live/tfblog (GAMESERVER_ZONE), as are the instance name,
# hostname and password secret: change them there too.
variable "zone" {
  type    = string
  default = "us-east4-a"
}

variable "subnet_cidr" {
  description = "Must not overlap the foundation's subnets in vpc-prod."
  type        = string
  default     = "10.20.0.0/24"
}

variable "registry_location" {
  description = "Region of the foundation's containers repository (live/prod's region)."
  type        = string
  default     = "us-central1"
}

variable "machine_type" {
  description = "About 1 GB plus 300 MB per player, and 4 threads, per the game's server guide."
  type        = string
  default     = "e2-standard-2"
}

variable "image_tag" {
  description = "Exact vintagestory-server build to run, <game version>-<commit> (from the image workflow's run summary). Snapshot the world before changing it; takes effect on the next start."
  type        = string
  default     = "1.22.7-56fb247" # PR #11: + Visible Ores And Minerals
}

variable "world_disk_size_gb" {
  type    = number
  default = 20
}

variable "domain_name" {
  type    = string
  default = "timothyfbowen.com"
}

variable "hostname" {
  description = "Players connect to <hostname>.<domain_name>, in a subzone the VM may update."
  type        = string
  default     = "play"
}

variable "idle_minutes" {
  description = "Power off after this long with no players connected."
  type        = number
  default     = 20
}

variable "max_run_hours" {
  description = "Hard limit per start, enforced by Compute Engine even if the VM is unresponsive."
  type        = number
  default     = 12
}

variable "graceful_shutdown_seconds" {
  description = "Time a stop allows for saving the world (1 to 3600)."
  type        = number
  default     = 600
}

variable "snapshot_retention_days" {
  type    = number
  default = 14
}
