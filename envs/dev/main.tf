locals {
  name = "tfplatform-dev"
}

module "vpc" {
  source = "../../modules/vpc"

  name       = local.name
  cidr_block = "10.0.0.0/16"
  az_count   = 2

  enable_nat_gateway         = true
  single_nat_gateway         = true # dev: one shared NAT to save cost; prod: false (one per AZ)
  enable_s3_gateway_endpoint = true
}

module "ecr" {
  source = "../../modules/ecr"

  name         = "${local.name}-app"
  force_delete = true # dev only: lets "terraform destroy" remove it even with images inside
}

module "app" {
  source = "../../modules/ecs-service"

  name            = local.name
  vpc_id          = module.vpc.vpc_id
  alb_subnet_ids  = module.vpc.public_subnet_ids
  task_subnet_ids = module.vpc.private_subnet_ids
  image           = "${module.ecr.repository_url}:${var.app_image_tag}"
  app_version     = var.app_image_tag
  desired_count   = 1

  # tasks need the NAT route before they can pull the image
  depends_on = [module.vpc]
}
