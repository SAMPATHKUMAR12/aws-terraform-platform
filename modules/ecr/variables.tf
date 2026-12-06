variable "name" {

  description = "The name of the ECR repository."
  type        = string

}


variable "keep_last_images" {
  description = "How many images to keep; older ones are deleted"
  type        = number
  default     = 10
}

variable "force_delete" {
  description = "Allow deleting the repository even if it contains images (true for dev only)"
  type        = bool
  default     = false
}

