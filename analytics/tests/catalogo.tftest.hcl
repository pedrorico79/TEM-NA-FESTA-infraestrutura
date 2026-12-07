# D3 (10, seção 11): tabelas do Glue com as colunas da seção 5, partition
# projection casando com os prefixos do bronze (10, seção 5; 05, B4) e o
# workgroup do Athena. Provedor AWS simulado. Desde a DA8 (19/11/2026) a
# camada não tem Lambda nem as tabelas da base POF/IBGE.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

run "D3_tabelas_e_projecao" {
  command = plan

  assert {
    condition = sort(keys(aws_glue_catalog_table.bronze)) == sort([
      "tendencias_produtos_resumo", "tendencias_produtos_serie", "tendencias_produtos_rejeicoes",
      "tendencias_produtos_serie_semanal", "tendencias_produtos_catalogo",
      "monitoramento_execucoes", "monitoramento_eventos",
      "logs_docker", "logs_auth", "logs_systemd",
    ])
    error_message = "o banco tnf_bronze tem as 10 tabelas: as 6 de 10, seção 6.1 (sem as da base POF, DA8), mais a série semanal, o catálogo e o monitoramento da coleta"
  }

  assert {
    condition     = aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].parameters["storage.location.template"] == "s3://bucket-bronze-000000000000-us-east-1/datasets/tendencias_produtos/resumo/env=$${env}/data_coleta=$${data_coleta}/"
    error_message = "a projeção do resumo segue datasets/tendencias_produtos/resumo/env=ENV/data_coleta=AAAA-MM-DD/"
  }

  assert {
    condition     = aws_glue_catalog_table.bronze["tendencias_produtos_serie"].parameters["storage.location.template"] == "s3://bucket-bronze-000000000000-us-east-1/datasets/tendencias_produtos/serie/env=$${env}/data_coleta=$${data_coleta}/"
    error_message = "a projeção dos produtos do sistema leva env e data_coleta"
  }

  assert {
    condition     = aws_glue_catalog_table.bronze["logs_docker"].parameters["storage.location.template"] == "s3://bucket-bronze-000000000000-us-east-1/logs/env=$${env}/source=docker/year=$${year}/month=$${month}/day=$${day}/"
    error_message = "a tabela de logs do Docker segue o layout de 05, B4"
  }

  assert {
    condition = (
      aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].parameters["projection.enabled"] == "true" &&
      aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].parameters["projection.data_coleta.type"] == "date" &&
      aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].parameters["projection.data_coleta.format"] == "yyyy-MM-dd" &&
      aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].parameters["projection.env.values"] == "dev,prod"
    )
    error_message = "partition projection por data_coleta (yyyy-MM-dd) e env (dev, prod)"
  }

  assert {
    condition = sort([for c in aws_glue_catalog_table.bronze["tendencias_produtos_resumo"].storage_descriptor[0].columns : c.name]) == sort([
      "produto_id", "produto_nome", "preco_venda", "popularidade_media", "popularidade_pico",
      "mes_pico", "fator_sazonalidade", "tipo_feriado_pico", "evento_associado",
      "produto_ativo", "termo_trends", "termo_referencia",
      "interesse_relativo_referencia_media", "interesse_relativo_referencia_pico",
    ])
    error_message = "o resumo tem os campos fixos do bruto dos produtos (10, seção 5), sem repetir a partição"
  }

  assert {
    condition     = join(",", sort([for c in aws_glue_catalog_table.bronze["tendencias_produtos_serie"].storage_descriptor[0].columns : c.name])) == "interesse_relativo_referencia,mes_parcial,mes_referencia,popularidade,produto_ativo,produto_id,termo_referencia,termo_trends"
    error_message = "a série tem produto, termos do Trends, mês de referência, popularidade, interesse relativo e mês parcial"
  }

  assert {
    condition = alltrue([
      for t in aws_glue_catalog_table.bronze : length(setintersection(
        [for c in t.storage_descriptor[0].columns : c.name],
        [for k in t.partition_keys : k.name],
      )) == 0
    ])
    error_message = "nenhuma coluna repete uma partição da própria tabela (env, data_coleta, year, month, day)"
  }

  assert {
    condition     = alltrue([for t in aws_glue_catalog_table.bronze : t.storage_descriptor[0].ser_de_info[0].serialization_library == "org.openx.data.jsonserde.JsonSerDe"])
    error_message = "as tabelas leem JSON Lines"
  }

  assert {
    condition = (
      aws_athena_workgroup.tnf.configuration[0].enforce_workgroup_configuration == true &&
      aws_athena_workgroup.tnf.configuration[0].bytes_scanned_cutoff_per_query == 1073741824 &&
      aws_athena_workgroup.tnf.configuration[0].result_configuration[0].output_location == "s3://tnf-athena-000000000000-us-east-1/resultados/"
    )
    error_message = "workgroup tnf com resultados obrigatórios no bucket de resultados e limite de 1 GB"
  }

  assert {
    condition     = aws_s3_bucket_lifecycle_configuration.results.rule[0].expiration[0].days == 30
    error_message = "resultados do Athena expiram em 30 dias"
  }
}
