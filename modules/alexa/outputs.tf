output "lambda_arn" {
  description = "ARN a colar em Endpoint no console da Alexa."
  value       = aws_lambda_function.this.arn
}

output "llm_private_ip" {
  value = try(aws_instance.llm[0].private_ip, null)
}
