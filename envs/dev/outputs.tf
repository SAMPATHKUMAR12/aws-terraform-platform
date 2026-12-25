output "vpc_id" {
  value = module.vpc.vpc_id
}

output "public_subnet_ids" {
  value = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}


output "ecr_repository_url" {
  value = module.ecr.repository_url
}
output "app_url" {
  value = module.app.url
}

output "ecs_cluster_name" {
  value = module.app.cluster_name
}

output "ecs_service_name" {
  value = module.app.service_name
}

output "nat_public_ips" {
  value = module.vpc.nat_public_ips
}
