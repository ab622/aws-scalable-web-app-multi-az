output "bucket_name" {
  value = aws_s3_bucket.static.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.static.arn
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.static.id
}

output "cloudfront_domain_name" {
  value = aws_cloudfront_distribution.static.domain_name
}
