# Skill da Alexa: Lambda na VPC (invocada direto pela Alexa, sem HTTPS próprio)
# consultando o RDS com usuário somente leitura, e uma EC2 privada com o Ollama
# para perguntas livres.

data "aws_iam_role" "lab" {
  name = "LabRole"
}

data "aws_caller_identity" "current" {}

locals {
  function_name = "tnf-${var.env}-alexa"
}

# --- Security groups (descrições sem acento: a API do EC2 só aceita ASCII) ----

resource "aws_security_group" "lambda" {
  name        = "${var.name_prefix}-alexa-lambda"
  description = "Lambda da Alexa"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name_prefix}-alexa-lambda" }
}

resource "aws_vpc_security_group_egress_rule" "lambda" {
  security_group_id = aws_security_group.lambda.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_lambda" {
  security_group_id            = var.rds_security_group_id
  description                  = "MySQL vindo da Lambda da Alexa"
  referenced_security_group_id = aws_security_group.lambda.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# --- LLM (Ollama) --------------------------------------------------------------

resource "aws_security_group" "llm" {
  count = var.llm_enabled ? 1 : 0

  name        = "${var.name_prefix}-alexa-llm"
  description = "Ollama da Alexa"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name_prefix}-alexa-llm" }
}

resource "aws_vpc_security_group_egress_rule" "llm" {
  count = var.llm_enabled ? 1 : 0

  security_group_id = aws_security_group.llm[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "llm_from_lambda" {
  count = var.llm_enabled ? 1 : 0

  security_group_id            = aws_security_group.llm[0].id
  description                  = "Ollama so para a Lambda"
  referenced_security_group_id = aws_security_group.lambda.id
  ip_protocol                  = "tcp"
  from_port                    = 11434
  to_port                      = 11434
}

resource "aws_vpc_security_group_ingress_rule" "llm_ssh" {
  count = var.llm_enabled ? 1 : 0

  security_group_id            = aws_security_group.llm[0].id
  description                  = "SSH vindo do bastion"
  referenced_security_group_id = var.bastion_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_instance" "llm" {
  count = var.llm_enabled ? 1 : 0

  ami                         = var.ami_id
  instance_type               = var.llm_instance_type
  subnet_id                   = var.subnet_ids[0]
  vpc_security_group_ids      = [aws_security_group.llm[0].id]
  key_name                    = var.key_name
  associate_public_ip_address = false

  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/user_data_llm.sh.tftpl", {
    model = var.llm_model
  })

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 30
    encrypted   = true
  }

  tags = {
    Name = "${var.name_prefix}-alexa-llm"
    Role = "alexa-llm"
  }

  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_vpc_security_group_egress_rule.llm]
}

# --- Lambda --------------------------------------------------------------------

data "archive_file" "lambda" {
  type        = "zip"
  source_dir  = var.source_dir
  output_path = var.zip_path
  excludes    = fileset(var.source_dir, "**/__pycache__/**")
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 14
}

resource "aws_lambda_function" "this" {
  function_name = local.function_name
  description   = "Skill da Alexa Tem na Festa"
  role          = data.aws_iam_role.lab.arn
  runtime       = "python3.12"
  handler       = "lambda_function.lambda_handler"
  memory_size   = 512
  timeout       = 8 # a Alexa espera no maximo 8 s

  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256

  vpc_config {
    subnet_ids         = var.subnet_ids
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      ALEXA_SKILL_ID    = var.skill_id
      DB_HOST           = var.db_endpoint
      DB_NAME           = var.db_name
      DB_USER           = var.db_user
      DB_PASSWORD_PARAM = var.db_password_param
      OLLAMA_URL        = var.llm_enabled ? "http://${aws_instance.llm[0].private_ip}:11434/api/generate" : ""
      MODEL_NAME        = var.llm_model
    }
  }

  depends_on = [aws_cloudwatch_log_group.this, aws_vpc_security_group_egress_rule.lambda]
}

# Só a skill informada pode invocar a função. Sem skill_id, ninguém pode.
resource "aws_lambda_permission" "alexa" {
  count = var.skill_id == "" ? 0 : 1

  statement_id       = "AllowAlexaSkill"
  action             = "lambda:InvokeFunction"
  function_name      = aws_lambda_function.this.function_name
  principal          = "alexa-appkit.amazon.com"
  event_source_token = var.skill_id
}
