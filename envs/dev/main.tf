locals {
  name = "tfplatform-dev"
}

module "vpc" {
  source = "../../modules/vpc"

  name       = local.name
  cidr_block = "10.0.0.0/16"
  az_count   = 2
}



module "ecr" {
  source = "../../modules/ecr"

  name         = "${local.name}-app"
  force_delete = true # dev only: lets "terraform destroy" remove it even with images inside
}
module "app" {
  source = "../../modules/ecs-service"

  name          = local.name
  vpc_id        = module.vpc.vpc_id
  subnet_ids    = module.vpc.public_subnet_ids
  image         = "${module.ecr.repository_url}:${var.app_image_tag}"
  app_version   = var.app_image_tag
  desired_count = 1
}
