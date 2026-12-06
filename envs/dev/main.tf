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