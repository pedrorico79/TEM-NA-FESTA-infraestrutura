# Grafana

`grafana.yml` cria o serviço `tnf-grafana` no último nó app já existente, sem criar EC2. O Grafana usa a rede host para obter do IMDSv2 as credenciais temporárias do perfil EC2. O ALB encaminha apenas `/grafana*` para a porta 3000 desse nó; a regra de segurança permite a porta 3000 somente ao ALB. O serviço monta a senha de administrador por Docker Secret e instala o plugin Amazon Athena.

O datasource provisionado aponta para `AwsDataCatalog`, banco `tnf_bronze`, workgroup `tnf` e região definida pelo ambiente. Ele usa AWS SDK Default, sem chaves estáticas. O perfil `LabInstanceProfile`/`LabRole` precisa poder consultar o workgroup, ler os metadados Glue e os prefixos Trends/monitoramento do bronze e ler/gravar em `resultados/` no bucket de resultados Athena.

Os dashboards de `dashboards/` são provisionados como arquivos JSON e são a fonte oficial da configuração. A edição pela interface do Grafana fica desativada. `modules/environment` calcula uma revisão a partir desses arquivos e o `infra up` publica configurações Docker versionadas.

Antes de abrir as dashboards, rode `infra analytics up` para criar o Glue/workgroup/view e execute `infra dataset run dev` ou `infra dataset run prod` para gerar a primeira coleta. A Lambda semanal versão v1.0.10 alimentará `monitoramento_execucoes`, `monitoramento_eventos` e a série semanal do Trends. A dashboard de TI usa o período selecionado para contar execuções, falhas, duração média, avisos e erros separadamente. A tabela “Detalhes das coletas com falha” identifica cada coleta que falhou; a tabela de mensagens mostra o ID da execução e o detalhe das ocorrências não resolvidas. Avisos de tentativa recuperada e de busca alternativa bem-sucedida são ocultados; erros finais, inclusive HTTP 429 sem recuperação, permanecem visíveis.

O datasource usa AWS SDK Default, sem chaves estáticas. A rede host evita aumentar o hop limit IMDSv2 dos nós ou alterar o LabRole compartilhado. O Grafana continua como uma réplica no último nó app, então depende desse nó estar saudável. O `LabRole` continua sendo um papel externo ao Terraform e precisa já ter as permissões Athena, Glue e S3 requeridas pelo datasource.
