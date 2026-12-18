variable "project_name" {
  description = "Project name used in resource names and tags."
  type        = string
}

variable "environment" {
  description = "Environment name used in resource names and tags."
  type        = string
}

variable "aws_region" {
  description = "AWS Region for all resources."
  type        = string
}

variable "scheduler_enabled" {
  description = "Enable the daily EventBridge Scheduler after manual validation."
  type        = bool
  default     = false
}
