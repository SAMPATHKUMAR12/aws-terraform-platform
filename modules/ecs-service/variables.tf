variable "name" {
  description = "Name prefix for all resources"
  type        = string
}

variable "vpc_id" {
  description = "VPC to deploy into"
  type        = string
}



variable "image" {
  description = "Full container image URI including tag"
  type        = string
}

variable "app_version" {
  description = "Version string passed to the app as APP_VERSION"
  type        = string
}

variable "container_port" {
  description = "Port the app listens on"
  type        = number
  default     = 8000
}

variable "cpu" {
  description = "Task CPU units (256 = 0.25 vCPU)"
  type        = number
  default     = 256
}

variable "memory" {
  description = "Task memory in MiB"
  type        = number
  default     = 512
}

variable "desired_count" {
  description = "Number of tasks to run"
  type        = number
  default     = 1
}

variable "health_check_path" {
  description = "Path the load balancer uses to check task health"
  type        = string
  default     = "/health"
}

variable "log_retention_days" {
  description = "How long to keep application logs"
  type        = number
  default     = 7
}

variable "container_insights" {
  description = "Enable ECS Container Insights (extra CloudWatch cost)"
  type        = bool
  default     = false
}

variable "alb_subnet_ids" {
  description = "Public subnets for the load balancer"
  type        = list(string)
}

variable "task_subnet_ids" {
  description = "Subnets for the ECS tasks (private in this setup)"
  type        = list(string)
}

variable "assign_public_ip" {
  description = "Give tasks a public IP (only needed in public subnets without a NAT gateway)"
  type        = bool
  default     = false
}
