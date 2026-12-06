locals {
  name = "tfplatform-dev"
}

module "vpc" {
  source = "../../modules/vpc"

  name       = local.name
  cidr_block = "10.0.0.0/16"
  az_count   = 2
}