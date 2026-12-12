output "db_instance_id" {
  value = aws_db_instance.postgres.identifier
}

output "db_endpoint_address" {
  value = aws_db_instance.postgres.address
}

output "db_endpoint_port" {
  value = aws_db_instance.postgres.port
}

output "db_name" {
  value = aws_db_instance.postgres.db_name
}

output "db_master_secret_arn" {
  value = aws_db_instance.postgres.master_user_secret[0].secret_arn
}
