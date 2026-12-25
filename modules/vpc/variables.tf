variable "name" {
  type        = string
  description = "Name prefix for all resources in the VPC"

}

variable "cidr_block" {
  type        = string
  description = "CIDR block for the VPC"
  default     = "10.0.0.0/16"
}

variable "az_count" {
  type        = number
  description = "Number of availability zones to use"
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be between 2 or 3 for high availability"
  }
}


variable "enable_nat_gateway" {
  description = "Create NAT gateway(s) so private subnets can reach the internet"
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheaper, dev) instead of one per AZ (high availability, prod)"
  type        = bool
  default     = true
}

variable "enable_s3_gateway_endpoint" {
  description = "Free S3 gateway endpoint so S3 traffic (e.g. ECR image layers) skips the NAT"
  type        = bool
  default     = true
}
