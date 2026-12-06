# Glue Data Catalog (10, seção 6.1): banco tnf_bronze com as tabelas
# declaradas aqui e partition projection. As partições são calculadas pelo
# Athena a partir do caminho no bronze (layouts de 10, seção 5, e 05, B4):
# uma coleta nova aparece na consulta sem crawler e sem MSCK REPAIR.
# Colunas que já são partição (data_coleta, env) não se repetem no schema.
# As colunas de cada tabela vêm de tabelas.json, a mesma fonte que o
# scripts/check-dictionary.sh confere com o dicionário de dados (D12).

resource "aws_glue_catalog_database" "bronze" {
  name        = "tnf_bronze"
  description = "Bronze do Tem Na Festa: coletas de tendências e logs dos nós (10)"
}

locals {
  bronze = "s3://${local.bronze_bucket_name}"

  colunas = jsondecode(file("${path.module}/tabelas.json"))

  # Projeção das partições de cada layout.
  proj_coleta = {
    "projection.data_coleta.type"          = "date"
    "projection.data_coleta.format"        = "yyyy-MM-dd"
    "projection.data_coleta.range"         = "2026-01-01,NOW"
    "projection.data_coleta.interval"      = "1"
    "projection.data_coleta.interval.unit" = "DAYS"
  }
  proj_env = {
    "projection.env.type"   = "enum"
    "projection.env.values" = join(",", var.dataset_envs)
  }
  proj_dia = {
    "projection.year.type"    = "integer"
    "projection.year.range"   = "2026,2036"
    "projection.month.type"   = "integer"
    "projection.month.range"  = "1,12"
    "projection.month.digits" = "2"
    "projection.day.type"     = "integer"
    "projection.day.range"    = "1,31"
    "projection.day.digits"   = "2"
  }

  env_coleta = ["env", "data_coleta"]
  env_dia    = ["env", "year", "month", "day"]

  tabelas = {
    tendencias_produtos_resumo = {
      descricao  = "Produtos do sistema: uma linha por produto por coleta e ambiente"
      prefixo    = "datasets/tendencias_produtos/resumo"
      particoes  = local.env_coleta
      template   = "env=$${env}/data_coleta=$${data_coleta}"
      projecao   = merge(local.proj_env, local.proj_coleta)
      colunas    = local.colunas["tendencias_produtos_resumo"]
      mapeamento = {}
    }
    tendencias_produtos_serie = {
      descricao  = "Produtos do sistema: popularidade por produto e mês de referência"
      prefixo    = "datasets/tendencias_produtos/serie"
      particoes  = local.env_coleta
      template   = "env=$${env}/data_coleta=$${data_coleta}"
      projecao   = merge(local.proj_env, local.proj_coleta)
      colunas    = local.colunas["tendencias_produtos_serie"]
      mapeamento = {}
    }
    tendencias_produtos_serie_semanal = {
      descricao  = "Produtos do sistema: interesse semanal por produto no Google Trends"
      prefixo    = "datasets/tendencias_produtos/serie_semanal"
      particoes  = local.env_coleta
      template   = "env=$${env}/data_coleta=$${data_coleta}"
      projecao   = merge(local.proj_env, local.proj_coleta)
      colunas    = local.colunas["tendencias_produtos_serie_semanal"]
      mapeamento = {}
    }
    tendencias_produtos_rejeicoes = {
      descricao  = "Produtos do sistema: rejeições e avisos (Sem dados suficientes)"
      prefixo    = "datasets/tendencias_produtos/rejeicoes"
      particoes  = local.env_coleta
      template   = "env=$${env}/data_coleta=$${data_coleta}"
      projecao   = merge(local.proj_env, local.proj_coleta)
      colunas    = local.colunas["tendencias_produtos_rejeicoes"]
      mapeamento = {}
    }
    tendencias_produtos_catalogo = {
      descricao  = "Catálogo completo do sistema, com produtos ativos e inativos"
      prefixo    = "datasets/tendencias_produtos/catalogo"
      particoes  = local.env_coleta
      template   = "env=$${env}/data_coleta=$${data_coleta}"
      projecao   = merge(local.proj_env, local.proj_coleta)
      colunas    = local.colunas["tendencias_produtos_catalogo"]
      mapeamento = {}
    }
    monitoramento_execucoes = {
      descricao  = "Uma linha por execução da coleta AWS de Trends"
      prefixo    = "monitoramento/execucoes"
      particoes  = local.env_dia
      template   = "env=$${env}/year=$${year}/month=$${month}/day=$${day}"
      projecao   = merge(local.proj_env, local.proj_dia)
      colunas    = local.colunas["monitoramento_execucoes"]
      mapeamento = {}
    }
    monitoramento_eventos = {
      descricao  = "Eventos de log emitidos durante cada execução AWS de Trends"
      prefixo    = "monitoramento/eventos"
      particoes  = local.env_dia
      template   = "env=$${env}/year=$${year}/month=$${month}/day=$${day}"
      projecao   = merge(local.proj_env, local.proj_dia)
      colunas    = local.colunas["monitoramento_eventos"]
      mapeamento = {}
    }
    logs_docker = {
      descricao  = "Logs dos containers dos nós web e app (05, B4; 02, seção 7.1)"
      prefixo    = "logs"
      particoes  = local.env_dia
      template   = "env=$${env}/source=docker/year=$${year}/month=$${month}/day=$${day}"
      projecao   = merge(local.proj_env, local.proj_dia)
      colunas    = local.colunas["logs_docker"]
      mapeamento = {}
    }
    logs_auth = {
      descricao  = "auth.log de todas as instâncias, inclusive o bastion (05, B4)"
      prefixo    = "logs"
      particoes  = local.env_dia
      template   = "env=$${env}/source=auth/year=$${year}/month=$${month}/day=$${day}"
      projecao   = merge(local.proj_env, local.proj_dia)
      colunas    = local.colunas["logs_auth"]
      mapeamento = {}
    }
    logs_systemd = {
      descricao  = "Unidades do systemd da lista de 02, seção 7.1 (05, B4)"
      prefixo    = "logs"
      particoes  = local.env_dia
      template   = "env=$${env}/source=systemd/year=$${year}/month=$${month}/day=$${day}"
      projecao   = merge(local.proj_env, local.proj_dia)
      colunas    = local.colunas["logs_systemd"]
      mapeamento = { "mapping.systemd_unit" = "_systemd_unit" }
    }
  }
}

resource "aws_glue_catalog_table" "bronze" {
  for_each = local.tabelas

  name          = each.key
  database_name = aws_glue_catalog_database.bronze.name
  description   = each.value.descricao
  table_type    = "EXTERNAL_TABLE"

  parameters = merge(
    {
      "classification"            = "json"
      "EXTERNAL"                  = "TRUE"
      "projection.enabled"        = "true"
      "storage.location.template" = "${local.bronze}/${each.value.prefixo}/${each.value.template}/"
    },
    each.value.projecao,
  )

  dynamic "partition_keys" {
    for_each = each.value.particoes
    content {
      name = partition_keys.value
      type = contains(["year", "month", "day"], partition_keys.value) ? "int" : "string"
    }
  }

  storage_descriptor {
    location      = "${local.bronze}/${each.value.prefixo}/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      name                  = "json"
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
      parameters = merge(
        { "ignore.malformed.json" = "true", "case.insensitive" = "true" },
        each.value.mapeamento,
      )
    }

    dynamic "columns" {
      for_each = each.value.colunas
      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}
