locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }

  vpc_name                      = "${var.project_name}-${var.environment}-quest017-vpc"
  subnet_name                   = "${var.project_name}-${var.environment}-quest017-subnet"
  private_route_table_name      = "${var.project_name}-${var.environment}-quest017-route-table"
  ssm_endpoint_name             = "${var.project_name}-${var.environment}-quest017-ssm-endpoint"
  ssm_messages_endpoint_name    = "${var.project_name}-${var.environment}-quest017-ssm-messages-endpoint"
  ssm_sg_name                   = "${var.project_name}-${var.environment}-quest017-ssm-sg"
  ec2_name                      = "${var.project_name}-${var.environment}-quest017-ec2"
  ec2_sg_name                   = "${var.project_name}-${var.environment}-quest017-ec2-sg"
  ec2_ssm_role_name             = "${var.project_name}-${var.environment}-quest017-ec2-ssm-role"
  ec2_ssm_instance_profile_name = "${var.project_name}-${var.environment}-quest017-ec2-ssm-instance-profile"
  rds_sg_name                   = "${var.project_name}-${var.environment}-quest017-rds-sg"
  aurora_postgresql_name        = "${var.project_name}-${var.environment}-quest017-aurora-postgresql"
  aurora_cluster_name           = "${var.project_name}-${var.environment}-quest017-aurora-cluster"
  aurora_instance_name          = "${var.project_name}-${var.environment}-quest017-aurora-instance"
  s3_endpoint_name              = "${var.project_name}-${var.environment}-quest017-s3-endpoint"
}