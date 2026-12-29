variable "cluster_name" {
  description = "Cluster name used as the prefix for IAM resources"
  type        = string
}

variable "environment" {
  description = "Deployment environment tag value"
  type        = string
}

variable "aws_region" {
  description = "AWS region the provider is configured for (Cost Explorer itself uses us-east-1)"
  type        = string
}
