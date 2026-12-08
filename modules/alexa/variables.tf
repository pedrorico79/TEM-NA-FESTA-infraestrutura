variable "env" { type = string }
variable "name_prefix" { type = string }
variable "vpc_id" { type = string }
variable "subnet_ids" {
  description = "Subnets app (com saída pela NAT)."
  type        = list(string)
}
variable "rds_security_group_id" { type = string }
variable "bastion_security_group_id" { type = string }
variable "key_name" { type = string }
variable "ami_id" { type = string }
variable "db_endpoint" { type = string }
variable "db_name" { type = string }
variable "db_user" { type = string }
variable "db_password_param" {
  description = "Nome do parâmetro SSM com a senha do usuário somente leitura."
  type        = string
}
variable "source_dir" { type = string }
variable "zip_path" { type = string }
variable "skill_id" { type = string }
variable "llm_enabled" { type = bool }
variable "llm_model" { type = string }
variable "llm_instance_type" { type = string }
