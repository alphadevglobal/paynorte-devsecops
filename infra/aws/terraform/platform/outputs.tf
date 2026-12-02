output "vpc_id" {
  value = module.network.vpc_id
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "pix_api_role_arn" {
  value = module.eks.pix_api_role_arn
}
