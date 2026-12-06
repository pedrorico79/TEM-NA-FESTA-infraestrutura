# Camada Glue e Athena

Esta camada cataloga no Glue os arquivos bronze do catálogo ativo/inativo, das séries mensais e semanais do Google Trends, do monitoramento de coletas e dos logs dos nós, cria o workgroup `tnf` do Athena e instala as visões de consulta. Ela é compartilhada entre os ambientes e não executa coletas.

- `infra analytics plan` mostra o plano do catálogo e do workgroup.
- `infra analytics up` aplica a camada, remove as tabelas e visões POF antigas e cria `vw_tendencias_produtos_atual` no Athena. Os objetos históricos no S3 não são apagados.
- `infra dataset run dev` ou `infra dataset run prod` aciona a Lambda de produtos do ambiente.

A Lambda `tnf-<env>-tendencias` é provisionada junto do ambiente em `modules/datasets`. Ela consulta a API do backend e grava `datasets/tendencias_produtos/{bruto,resumo,serie,serie_semanal,catalogo,rejeicoes}/` e `monitoramento/{execucoes,eventos}/` no bronze. A série mensal mantém os resumos; a série semanal alimenta o gráfico de evolução em diferentes períodos. A origem POF não faz parte desta camada.

Consultas: workgroup `tnf`, banco `tnf_bronze`. O datasource do Grafana usa o perfil AWS do nó app onde o serviço roda; ele precisa de consulta no workgroup `tnf`, leitura Glue/S3 apenas das tabelas Trends e monitoramento, e acesso de escrita/leitura ao prefixo `resultados/` do bucket de resultados. A coluna `date` das tabelas de logs precisa de aspas (`"date"`).
