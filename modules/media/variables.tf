variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "name_prefix" {
  description = "Bucket names are global; prefix with something unique like the project ID."
  type        = string
}

variable "upload_origins" {
  description = "Browser origins allowed to PUT to signed upload URLs."
  type        = list(string)
}
