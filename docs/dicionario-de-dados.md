# Dicionário de dados do Tem Na Festa

Fonte única e versionada do dicionário de dados (spec 10, seção 10; DA6). Cobre a coleta dos produtos ativos e inativos do sistema com o Google Trends, as tabelas Glue/Athena do bronze e o banco MySQL. A coleta lê os produtos não deletados pela API do backend e consulta `produto_nome`; se um nome iniciado por `Cento de` não tiver dados, tenta os sabores sem o prefixo. Sabores separados por `/`, vírgula ou `e` são consultados individualmente e, se mais de um retornar dados, `termo_trends` registra aquele de maior interesse relativo médio. A base POF/IBGE ("aquisição alimentar por unidade da federação") saiu da coleta em 19/11/2026 (spec 10, DA8).

O `make dict` (`scripts/check-dictionary.sh`, na branch `develop`) confere este arquivo com o script do banco na tag `db_schema_ref`, com as colunas das tabelas do Glue (`analytics/tabelas.json`) e com os campos do arquivo bruto da coleta. Ele recusa tabela ou coluna faltando, sobrando ou com tipo diferente (D12). Por isso as tabelas abaixo seguem um formato fixo: o título de cada uma traz o nome entre crases e a primeira coluna traz o nome do campo entre crases.

**Sensibilidade:** *pessoal* é dado pessoal pela LGPD (nome, contato, endereço, email); *segredo* nunca aparece em exemplo nem sai do banco; *interna* é dado do negócio sem identificação de pessoa; *pública* é o índice retornado pelo Google Trends.

## 1. Coleta: produtos ativos e Google Trends

A Lambda `tnf-<env>-tendencias` (módulo `datasets` do ambiente) busca os produtos ativos e inativos não deletados no backend e grava uma carga completa por ambiente e data de coleta, toda segunda-feira às 09:00 de São Paulo (`dataset_schedule`) ou pelo `infra dataset run <env>`. A coleta local gera o mesmo layout sob `arquivos-gerados/datasets/tendencias_produtos/`; na AWS, os arquivos vão para o bucket bronze.

```text
datasets/tendencias_produtos/{bruto,resumo,serie,serie_semanal,catalogo,rejeicoes}/env={env}/data_coleta=AAAA-MM-DD/
monitoramento/{execucoes,eventos}/env={env}/year=AAAA/month=MM/day=DD/
```

O CSV bruto (`tendencias_produtos_sistema.csv`) é UTF-8 com BOM, separador `;` e fim de linha `\r\n`. Os JSON Lines têm um objeto por linha. A coleta tenta primeiro `produto_nome`; se ele começar com `Cento de` e vier sem dados, tenta os sabores sem esse prefixo. Sabores separados por `/`, vírgula ou `e` são consultados individualmente. `termo_trends` registra o termo escolhido para a série.

### `tendencias_produtos.bruto`

Uma linha por produto com dados suficientes no Trends. As colunas mensais `AAAA-MM` cobrem os 12 meses mais recentes; o mês corrente é parcial.

| Campo | Papel | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|---|
| `produto_id` | Chave do produto | inteiro | 10 | sim | ID do produto retornado pela API; não nulo e sem repetição | 12 | Identificador do produto no sistema | PK (com `data_coleta`); FK → `tem_na_festa.produto.id` | interna |
| `produto_nome` | Nome do produto | texto | 100 | sim | Nome do produto não deletado, sem espaços nas pontas | Bolo de pote | Nome cadastrado no sistema | | interna |
| `termo_trends` | Termo consultado | texto | 100 | sim | Nome cadastrado; para `Cento de <doce>` sem dados, usa o termo alternativo escolhido pelo maior interesse relativo médio | Beijinho | Termo do Google Trends que gerou a série | | interna |
| `preco_venda` | Preço cadastrado | decimal | 10,2 | não | Numérico quando fornecido; pode ser nulo | 12.50 | Preço informado pela API | | interna |
| `produto_ativo` | Situação no catálogo | booleano | — | sim | `true` ou `false`, como devolvido pelo backend | true | Indica se o produto está ativo no sistema | | interna |
| `termo_referencia` | Referências comuns | texto | 100 | sim | Conjunto de termos comparadores usados nos lotes do Trends | Brigadeiro + Brownie | Termos de referência que tornam os lotes comparáveis | | pública |
| `data_coleta` | Data da coleta | data | 10 | sim | `YYYY-MM-DD`, fuso de São Paulo | 2026-11-19 | Data de execução; vira a partição `data_coleta` no bronze | | interna |
| `AAAA-MM` (12 colunas) | Popularidade mensal | decimal | 5,2 | não | Índice de 0 a 100; célula vazia se não houver observação no mês | 44.0 | Média mensal do Google Trends | | pública |
| `popularidade_media` | Média do período | decimal | 5,2 | sim | Média dos valores mensais disponíveis, 0 a 100 | 31.4 | Média da popularidade mensal | | pública |
| `popularidade_pico` | Pico do período | decimal | 5,2 | sim | Máximo mensal, 0 a 100 | 100.0 | Maior popularidade mensal | | pública |
| `mes_pico` | Mês do pico | inteiro | 2 | sim | Mês de 1 a 12; em empate prevalece o primeiro mês cronológico | 12 | Mês associado ao pico | | pública |
| `fator_sazonalidade` | Sazonalidade | decimal | variável, 2 casas | sim | `popularidade_pico / popularidade_media`, arredondado a duas casas | 3.18 | Pico dividido pela média | | pública |
| `tipo_feriado_pico` | Classificação do pico | texto | 30 | sim | Atualmente fixo como `Sazonalidade Comercial` | Sazonalidade Comercial | Tipo do evento associado | | pública |
| `evento_associado` | Evento do calendário | texto | 60 | sim | Um dos 12 eventos do calendário comercial (abaixo), definido pelo `mes_pico` | Festas de Fim de Ano / Natal | Evento associado ao mês do pico | | pública |
| `interesse_relativo_referencia_media` | Interesse relativo médio | decimal | 8,2 | sim | Média mensal de produto ÷ média geométrica das referências × 100 | 179.77 | Índice comparável entre lotes; ordena o arquivo | | pública |
| `interesse_relativo_referencia_pico` | Interesse relativo no pico | decimal | 8,2 | sim | Máximo mensal do mesmo índice | 312.50 | Maior interesse relativo do período | | pública |

### `resumo.jsonl`

Uma linha JSON por produto e coleta. Contém os campos fixos do CSV bruto, exceto as 12 colunas mensais. Inclui `produto_ativo`, `termo_trends`, `termo_referencia` e as métricas relativas entre produto e as referências comuns. Produtos sem dados suficientes no Trends ficam fora do resumo e são registrados como aviso em `rejeicoes.jsonl`.

### `serie.jsonl`

Uma linha JSON por produto e mês de referência; até 12 linhas por produto e coleta.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo | Descrição |
|---|---|---|---|---|---|---|
| `produto_id` | inteiro | 10 | sim | ID do produto retornado pela API | 12 | Relaciona ao produto do resumo |
| `termo_trends` | texto | 100 | sim | Termo escolhido pelo maior interesse relativo médio entre as alternativas que retornaram dados | Beijinho | Termo pesquisado no Trends para esta série |
| `produto_ativo` | booleano | — | sim | Status devolvido pelo backend | false | Indica se o produto está ativo no catálogo |
| `termo_referencia` | texto | 100 | sim | Conjunto de referências comuns dos lotes | Brigadeiro + Brownie | Termos comparadores do Trends |
| `mes_referencia` | texto | 7 | sim | `YYYY-MM`, em ordem cronológica | 2026-10 | Mês da observação |
| `popularidade` | decimal ou nulo | 5,2 | não | Índice de 0 a 100; nulo sem observação no mês | 44.0 | Média mensal do Trends |
| `interesse_relativo_referencia` | decimal ou nulo | 8,2 | não | Índice produto/média geométrica das referências × 100 | 179.77 | Índice comparável entre lotes |
| `mes_parcial` | booleano | — | sim | `true` no mês corrente; `false` nos anteriores | true | Indica mês incompleto |
| `data_coleta` | data | 10 | sim | `YYYY-MM-DD`, fuso de São Paulo | 2026-11-19 | Versão da coleta |

Chave lógica da série: `produto_id` + `mes_referencia` + `data_coleta`.

### `serie_semanal.jsonl`

Uma linha por produto e semana retornada pelo Google Trends; em geral, até 52 linhas por produto e coleta. A série mensal continua sendo usada para as métricas sazonais; esta série alimenta o gráfico de evolução em intervalos curtos e longos.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo | Descrição |
|---|---|---|---|---|---|---|
| `produto_id` | inteiro | 10 | sim | ID do produto retornado pela API | 12 | Relaciona ao produto do resumo |
| `produto_nome` | texto | 100 | sim | Nome cadastrado no sistema | Brigadeiro | Produto do catálogo |
| `termo_trends` | texto | 100 | sim | Termo que gerou a série | Brigadeiro | Consulta feita ao Trends |
| `produto_ativo` | booleano | — | sim | Status devolvido pelo backend | true | Estado no catálogo |
| `termo_referencia` | texto | 100 | sim | Conjunto de referências comuns dos lotes | Brigadeiro + Brownie | Termos comparadores |
| `data_referencia` | texto | 10 | sim | `YYYY-MM-DD` da observação semanal | 2026-11-29 | Data da semana retornada pelo Trends |
| `popularidade` | decimal ou nulo | 5,2 | não | Índice de 0 a 100 | 42.0 | Popularidade semanal do Trends |
| `interesse_relativo_referencia` | decimal ou nulo | 8,2 | não | Índice produto/média geométrica das referências × 100 | 179.77 | Índice relativo comparável entre lotes |
| `data_coleta` | data | 10 | sim | `YYYY-MM-DD`, fuso de São Paulo | 2026-12-05 | Versão da coleta; partição bronze |

### `rejeicoes.jsonl`

Uma linha JSON por validação ou aviso. Campos: `produto_id` (inteiro ou nulo), `produto` (texto ou nulo), `regra` (texto), `motivo` (texto), `severidade` (`bloqueante` ou `aviso`) e `data_ocorrencia` (timestamp ISO 8601 com fuso de São Paulo). O arquivo vazio indica que não houve rejeições.

### `catalogo.jsonl` e `monitoramento/`

`catalogo.jsonl` preserva todos os produtos não deletados, inclusive inativos e sem dados suficientes no Trends. Campos: `produto_id`, `produto_nome`, `termo_trends`, `produto_ativo`, `preco_venda` e partição `data_coleta`. Para itens sem série, `termo_trends` lista as alternativas tentadas. Na AWS, `monitoramento/execucoes` guarda uma linha por invocação da Lambda (início/fim, status, duração e contagens); `monitoramento/eventos` guarda nível, etapa, mensagem e timestamp de cada evento. Ambos usam partições `env`, `year`, `month` e `day`.

Os JSONL de monitoramento armazenam a execução AWS e seus eventos sem credenciais.

## 2. Tabelas do Athena (banco `tnf_bronze`)

Tabelas declaradas no Glue sobre o bronze, com *partition projection* (10, seção 6.1). As colunas de partição (`data_coleta`, `env`, `year`, `month`, `day`) vêm do caminho e não se repetem no schema. Os tipos são os do Glue/Athena.

### `tnf_bronze.tendencias_produtos_resumo`

Produtos com dados no Trends por coleta; partições `env` e `data_coleta`. A visão `vw_tendencias_produtos_atual` parte do catálogo completo para incluir inativos e itens sem dados.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `produto_id` | int | 10 | sim | `produto.id` do banco, único por coleta | 12 | Produto do sistema | PK (com `env` e `data_coleta`); FK → `tem_na_festa.produto.id` | interna |
| `produto_nome` | string | 100 | sim | `produto.nome`, sem espaços nas pontas | Bolo de pote | Nome cadastrado no sistema | | interna |
| `termo_trends` | string | 100 | sim | Nome cadastrado ou alternativa sem `Cento de` escolhida pelo maior interesse relativo médio | Beijinho | Termo consultado no Trends que gerou a série | | interna |
| `produto_ativo` | boolean | 1 | sim | Status devolvido pelo backend | true | Estado do produto no catálogo | | interna |
| `preco_venda` | double | 10,2 | não | Maior ou igual a zero | 12.5 | Preço cadastrado | | interna |
| `termo_referencia` | string | 100 | sim | Conjunto de referências comuns dos lotes | Brigadeiro + Brownie | Termos comparadores para os índices relativos | | pública |
| `popularidade_media` | double | 5,2 | sim | Maior ou igual a zero | 31.4 | Média mensal | | pública |
| `popularidade_pico` | double | 5,2 | sim | 0 a 100 | 100.0 | Pico mensal | | pública |
| `mes_pico` | int | 2 | não | 1 a 12 | 12 | Mês do pico | | pública |
| `fator_sazonalidade` | double | 5,2 | não | Maior que zero; vazio com média zero | 3.18 | Pico ÷ média | | pública |
| `tipo_feriado_pico` | string | 30 | sim | `Sazonalidade Comercial` | Sazonalidade Comercial | Tipo do evento | | pública |
| `evento_associado` | string | 60 | não | Calendário comercial da seção 1 | Festas de Fim de Ano / Natal | Evento do mês do pico | | pública |
| `interesse_relativo_referencia_media` | double | 8,2 | não | Média mensal de produto/média geométrica das referências × 100 | 179.77 | Índice relativo médio entre lotes | | pública |
| `interesse_relativo_referencia_pico` | double | 8,2 | não | Máximo mensal de produto/média geométrica das referências × 100 | 208.92 | Pico do índice relativo entre lotes | | pública |

### `tnf_bronze.tendencias_produtos_serie`

Formato longo da base dos produtos; partições `env` e `data_coleta`.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `produto_id` | int | 10 | sim | `produto.id` do banco | 12 | Produto do sistema | PK (com `mes_referencia`, `env` e `data_coleta`) | interna |
| `termo_trends` | string | 100 | sim | Termo escolhido pelo maior interesse relativo médio entre as alternativas com dados | Beijinho | Termo consultado no Trends | | interna |
| `produto_ativo` | boolean | 1 | sim | Status devolvido pelo backend | false | Estado do produto no catálogo | | interna |
| `termo_referencia` | string | 100 | sim | Conjunto de referências comuns dos lotes | Brigadeiro + Brownie | Termos comparadores para os índices relativos | | pública |
| `mes_referencia` | string | 7 | sim | `YYYY-MM`, os últimos 12 meses | 2026-10 | Mês da popularidade | PK | pública |
| `popularidade` | double | 5,2 | não | 0 a 100; vazio sem dado no mês | 44.0 | Popularidade média do mês | | pública |
| `interesse_relativo_referencia` | double | 8,2 | não | Índice produto/média geométrica das referências × 100 | 179.77 | Índice relativo comparável entre lotes | | pública |
| `mes_parcial` | boolean | 1 | sim | `true` só no mês corrente | true | Mês ainda incompleto na coleta | | interna |

### `tnf_bronze.tendencias_produtos_serie_semanal`

Série semanal do Google Trends para cada coleta; partições `env` e `data_coleta`. Usada no gráfico de evolução para que períodos de 90 dias exibam vários pontos em vez de apenas médias mensais.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `produto_id` | int | 10 | sim | `produto.id` do banco | 12 | Produto do sistema | PK (com `data_referencia`, `env` e `data_coleta`) | interna |
| `produto_nome` | string | 100 | sim | Nome cadastrado no sistema | Brigadeiro | Produto do catálogo | | interna |
| `termo_trends` | string | 100 | sim | Termo consultado | Brigadeiro | Busca que gerou a série | | interna |
| `produto_ativo` | boolean | 1 | sim | Status devolvido pelo backend | true | Estado do produto no catálogo | | interna |
| `termo_referencia` | string | 100 | sim | Conjunto de referências comuns dos lotes | Brigadeiro + Brownie | Termos comparadores para o índice relativo | | pública |
| `data_referencia` | string | 10 | sim | `YYYY-MM-DD`, ordem cronológica | 2026-11-29 | Data da observação semanal | PK | pública |
| `popularidade` | double | 5,2 | não | 0 a 100 | 42.0 | Popularidade semanal nativa do Trends | | pública |
| `interesse_relativo_referencia` | double | 8,2 | não | Índice produto/média geométrica das referências × 100 | 179.77 | Índice relativo comparável entre lotes | | pública |

### `tnf_bronze.tendencias_produtos_catalogo`

Inventário completo de produtos não deletados, incluindo ativos e inativos; partições `env` e `data_coleta`.

| Campo | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `produto_id` | int | sim | ID do produto na API |
| `produto_nome` | string | sim | Nome cadastrado no sistema |
| `termo_trends` | string | sim | Termo selecionado no Trends; se não houver dados, lista os sabores alternativos tentados |
| `produto_ativo` | boolean | sim | Estado do produto no sistema |
| `preco_venda` | double | não | Preço cadastrado |

### `tnf_bronze.monitoramento_execucoes`

Uma linha por invocação da Lambda de coleta; partições `env`, `year`, `month` e `day`. `data_coleta` aqui é uma coluna comum, não partição.

| Campo | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `execucao_id` | string | sim | ID da execução (o request ID da Lambda) |
| `inicio` | string | sim | Início da execução, ISO 8601 |
| `fim` | string | sim | Fim da execução, ISO 8601 |
| `status` | string | sim | `ok` ou `falha` |
| `data_coleta` | string | sim | Data da coleta, `YYYY-MM-DD` |
| `produtos_catalogo` | int | sim | Produtos não deletados lidos do backend |
| `produtos_ativos` | int | sim | Quantos estavam ativos |
| `produtos_inativos` | int | sim | Quantos estavam inativos |
| `produtos_com_dados` | int | sim | Produtos com série suficiente no Trends |
| `rejeicoes` | int | sim | Linhas gravadas em `rejeicoes.jsonl` |
| `duracao_segundos` | double | sim | Duração da execução |
| `motivo` | string | não | Motivo da falha; vazio quando `ok` |

### `tnf_bronze.monitoramento_eventos`

Eventos de log emitidos durante cada execução; partições `env`, `year`, `month` e `day`.

| Campo | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `timestamp` | string | sim | Momento do evento, ISO 8601 |
| `execucao_id` | string | sim | Liga o evento à linha de `monitoramento_execucoes` |
| `nivel` | string | sim | Nível do log (`INFO`, `WARNING`, `ERROR`) |
| `etapa` | string | sim | Etapa da coleta que emitiu o evento |
| `mensagem` | string | sim | Texto do evento, sem credenciais |

### `tnf_bronze.tendencias_produtos_rejeicoes`

Rejeições e avisos da base dos produtos; partições `env` e `data_coleta`. Mesmo contrato JSONL de rejeições da coleta do sistema.

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `produto_id` | int | 10 | não | `produto.id`, vazio em falha geral | 7 | Produto afetado | | interna |
| `produto` | string | 100 | não | Nome do produto | Brigadeiro | Produto afetado | | interna |
| `regra` | string | 30 | sim | Camada da regra: estrutural, identificação, domínio, integridade, temporal, negócio ou coleta externa | coleta externa | Regra que falhou | | interna |
| `motivo` | string | 300 | sim | Texto livre, sem email, senha nem cookie | Sem dados suficientes no Google Trends nos últimos 12 meses | O que aconteceu | | interna |
| `severidade` | string | 10 | sim | `bloqueante` ou `aviso` | aviso | Se interrompeu a coleta | | interna |
| `data_ocorrencia` | string | 25 | sim | ISO 8601 com fuso de São Paulo | 2026-11-02T10:15:40-03:00 | Quando a regra falhou | | interna |

### `tnf_bronze.logs_docker`

Saída dos containers dos nós web e app, gravada pelo Fluent Bit (02, seção 7.1; 05, B4); partições `env`, `year`, `month` e `day` (UTC).

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `date` | string | 30 | sim | ISO 8601 em UTC | 2026-11-02T12:00:01.512Z | Hora do registro (use `"date"` entre aspas no Athena) | | interna |
| `log` | string | livre | sim | Linha do container | GET / HTTP/1.1 200 | Mensagem | | pessoal (pode conter dados do sistema) |
| `stream` | string | 6 | sim | `stdout` ou `stderr` | stdout | Saída do container | | interna |
| `attrs` | map<string,string> | livre | não | Rótulos do Swarm (`com.docker.swarm.service.name`, `com.docker.stack.namespace`) | {"com.docker.swarm.service.name":"tnf-web_frontend"} | Serviço e stack | | interna |
| `host` | string | 63 | sim | Hostname do nó | tem-na-festa-dev-web-1 | Nó de origem | | interna |
| `role` | string | 7 | sim | `web` ou `app` | web | Papel do nó | | interna |
| `log_file` | string | 255 | sim | Caminho do arquivo de log do container | /var/lib/docker/containers/ab12/ab12-json.log | Arquivo lido | | interna |

### `tnf_bronze.logs_auth`

`auth.log` de todas as instâncias, inclusive o bastion (05, B4).

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `date` | string | 30 | sim | ISO 8601 em UTC | 2026-11-02T12:03:44.000Z | Hora do registro | | interna |
| `ident` | string | 30 | não | Programa que registrou | sshd | Origem da linha | | interna |
| `pid` | string | 10 | não | Número do processo | 1432 | Processo | | interna |
| `message` | string | livre | sim | Linha do auth.log | Accepted publickey for ubuntu from 10.0.0.10 | Mensagem | | pessoal (IP de acesso) |
| `host` | string | 63 | sim | Hostname do nó | tem-na-festa-dev-bastion | Nó de origem | | interna |
| `role` | string | 7 | sim | `web`, `app` ou `bastion` | bastion | Papel do nó | | interna |

### `tnf_bronze.logs_systemd`

Unidades do systemd da lista de 02, seção 7.1 (docker, ssh, fluent-bit, cloud-init, tnf-converge).

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `date` | string | 30 | sim | ISO 8601 em UTC | 2026-11-02T12:00:30.000Z | Hora do registro | | interna |
| `message` | string | livre | sim | Mensagem da unidade (`MESSAGE`) | converge: ready | Mensagem | | interna |
| `systemd_unit` | string | 60 | sim | Uma das unidades de 02, seção 7.1 (`_SYSTEMD_UNIT`) | tnf-converge.service | Unidade de origem | | interna |
| `priority` | string | 1 | não | 0 a 7 (syslog) | 6 | Prioridade | | interna |
| `host` | string | 63 | sim | Hostname do nó | tem-na-festa-dev-app-1 | Nó de origem | | interna |
| `role` | string | 7 | sim | `web`, `app` ou `bastion` | app | Papel do nó | | interna |

## 3. Banco MySQL `tem_na_festa`

Tabelas do script `script-bd-tem-na-festa.sql` do repositório `TEM-NA-FESTA-database`, na tag `db_schema_ref` (05, B5). É a base interna que pode ser cruzada no futuro com o Trends pelo `produto_id`. O tipo é o do script.

```mermaid
erDiagram
  endereco ||--o{ cliente : "endereço principal"
  endereco ||--o{ pedido : "endereço de entrega"
  perfil ||--o{ usuario : perfil
  cliente ||--o{ pedido : faz
  usuario ||--o{ pedido : registra
  evento ||--o{ pedido : agrupa
  pedido ||--o{ item_pedido : contém
  produto ||--o{ item_pedido : "vendido em"
  pedido ||--o{ pagamento : recebe
  metodo_pagamento ||--o{ pagamento : "forma de"
  usuario ||--o{ pagamento : registra
  pedido ||--o{ historico_status_pedido : "muda de status"
  usuario ||--o{ historico_status_pedido : altera
  usuario ||--o{ lembrete : cria
```

### `tem_na_festa.endereco`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 3 | Identificador | PK | interna |
| `cep` | VARCHAR(8) | 8 | sim | 8 dígitos, sem traço | 01310100 | CEP | | pessoal |
| `logradouro` | VARCHAR(150) | 150 | sim | Texto | Avenida Paulista | Rua ou avenida | | pessoal |
| `numero` | VARCHAR(10) | 10 | sim | Texto (aceita "s/n") | 1578 | Número | | pessoal |
| `complemento` | VARCHAR(100) | 100 | não | Texto | Apto 12 | Complemento | | pessoal |
| `bairro` | VARCHAR(100) | 100 | sim | Texto | Bela Vista | Bairro | | pessoal |
| `cidade` | VARCHAR(100) | 100 | sim | Texto | São Paulo | Cidade | | pessoal |
| `estado` | CHAR(2) | 2 | sim | Sigla da UF | SP | Estado | | pessoal |

### `tem_na_festa.cliente`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 14 | Identificador | PK | interna |
| `nome` | VARCHAR(100) | 100 | sim | Texto | Maria Souza | Nome do cliente | | pessoal |
| `telefone` | VARCHAR(20) | 20 | não | Com DDI e DDD | +55 11 98765-4321 | Telefone | | pessoal |
| `whatsapp` | VARCHAR(20) | 20 | não | Com DDI e DDD; destino das notificações | +55 11 98765-4321 | WhatsApp | | pessoal |
| `instagram` | VARCHAR(50) | 50 | não | Usuário, com ou sem @ | @mariasouza | Instagram | | pessoal |
| `data_cadastro` | DATE | 10 | sim | `YYYY-MM-DD` | 2026-09-15 | Data do cadastro | | interna |
| `anotacoes` | TEXT | 65535 | não | Texto livre | Prefere retirar à tarde | Observações internas | | pessoal |
| `endereco_id` | BIGINT | 19 | não | Endereço existente | 3 | Endereço principal | FK → endereco.id | interna |
| `is_ativo` | BOOLEAN | 1 | sim | Padrão verdadeiro | 1 | Cliente ativo | | interna |
| `is_deletado` | BOOLEAN | 1 | sim | Padrão falso (exclusão lógica) | 0 | Excluído | | interna |

### `tem_na_festa.perfil`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 1 | Identificador | PK | interna |
| `nome` | VARCHAR(50) | 50 | sim | `ADMIN` dá o papel `ROLE_ADMIN` no backend | ADMIN | Nome do perfil | | interna |
| `descricao` | TEXT | 65535 | não | Texto | Administrador | Descrição | | interna |

### `tem_na_festa.usuario`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 2 | Identificador | PK | interna |
| `nome` | VARCHAR(100) | 100 | sim | Texto | Ana Lima | Nome do usuário | | pessoal |
| `email` | VARCHAR(100) | 100 | sim | Único, em minúsculas | ana@temnafesta.com.br | Login | | pessoal |
| `senha` | VARCHAR(255) | 255 | sim | Hash BCrypt (`$2a$`), senha de 8 a 72 caracteres | *(nunca exibido)* | Hash da senha | | segredo |
| `is_ativo` | BOOLEAN | 1 | sim | Padrão verdadeiro | 1 | Usuário ativo | | interna |
| `is_deletado` | BOOLEAN | 1 | sim | Padrão falso | 0 | Excluído | | interna |
| `data_criacao` | DATETIME | 19 | sim | `YYYY-MM-DD HH:MM:SS`, horário de São Paulo | 2026-10-20 14:02:11 | Criação | | interna |
| `perfil_id` | BIGINT | 19 | sim | Perfil existente | 1 | Perfil | FK → perfil.id | interna |

### `tem_na_festa.evento`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 4 | Identificador | PK | interna |
| `nome` | VARCHAR(100) | 100 | sim | Texto | Páscoa 2027 | Nome do evento | | interna |
| `data_inicio` | DATE | 10 | sim | `YYYY-MM-DD`, até `data_fim` | 2027-03-15 | Início | | interna |
| `data_fim` | DATE | 10 | sim | `YYYY-MM-DD` | 2027-03-28 | Fim | | interna |
| `is_ativo` | BOOLEAN | 1 | sim | Padrão verdadeiro | 1 | Evento ativo | | interna |
| `is_deletado` | BOOLEAN | 1 | sim | Padrão falso | 0 | Excluído | | interna |

### `tem_na_festa.pedido`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 120 | Identificador | PK | interna |
| `data_pedido` | DATETIME | 19 | sim | Horário de São Paulo | 2026-10-28 10:15:00 | Quando foi feito | | interna |
| `data_entrega` | DATETIME | 19 | sim | Igual ou depois de `data_pedido` | 2026-11-01 16:00:00 | Entrega ou retirada | | interna |
| `valor_total` | DECIMAL(10,2) | 10,2 | sim | Maior ou igual a zero | 245.00 | Valor do pedido | | interna |
| `desconto_pedido` | DECIMAL(10,2) | 10,2 | sim | Padrão 0.00; maior ou igual a zero | 10.00 | Desconto aplicado ao pedido (script do banco v1.0.1) | | interna |
| `taxa_entrega` | DECIMAL(10,2) | 10,2 | não | Padrão 0.00 | 15.00 | Taxa de entrega | | interna |
| `observacao` | TEXT | 65535 | não | Texto livre | Escrever "Parabéns, Lia" | Observação | | pessoal |
| `status_producao` | VARCHAR(50) | 50 | sim | RASCUNHO, AGUARDANDO_SINAL, CONFIRMADO, EM_PRODUCAO, PRONTO_PARA_ENTREGA, ENTREGUE ou CANCELADO (`StatusProducaoEnum` do backend; o banco guarda texto livre) | CONFIRMADO | Situação da produção | | interna |
| `cliente_id` | BIGINT | 19 | sim | Cliente existente | 14 | Cliente | FK → cliente.id | interna |
| `usuario_id` | BIGINT | 19 | sim | Usuário existente | 2 | Quem registrou | FK → usuario.id | interna |
| `evento_id` | BIGINT | 19 | não | Evento existente | 4 | Evento do pedido | FK → evento.id | interna |
| `endereco_entrega_id` | BIGINT | 19 | não | Vazio = retirada no local | 3 | Endereço de entrega | FK → endereco.id | interna |
| `is_ativo` | BOOLEAN | 1 | sim | Padrão verdadeiro | 1 | Pedido ativo | | interna |
| `is_deletado` | BOOLEAN | 1 | sim | Padrão falso | 0 | Excluído | | interna |

### `tem_na_festa.metodo_pagamento`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 1 | Identificador | PK | interna |
| `nome` | VARCHAR(50) | 50 | sim | Texto | PIX | Forma de pagamento | | interna |

### `tem_na_festa.pagamento`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 88 | Identificador | PK | interna |
| `valor` | DECIMAL(10,2) | 10,2 | sim | Maior que zero | 122.50 | Valor pago | | interna |
| `data_pagamento` | DATETIME | 19 | sim | Horário de São Paulo | 2026-10-28 10:20:00 | Quando foi pago | | interna |
| `tipo_pagamento` | VARCHAR(30) | 30 | sim | SINAL, QUITACAO ou INTEGRAL (`TipoPagamentoEnum` do backend; o padrão do script, `BIGINTEGRAL`, é um erro de digitação) | SINAL | Tipo do pagamento | | interna |
| `status_pagamento` | VARCHAR(30) | 30 | sim | PENDENTE, CONFIRMADO ou CANCELADO (`StatusPagamentoEnum`; padrão CONFIRMADO) | CONFIRMADO | Situação do pagamento | | interna |
| `metodo_pagamento_id` | BIGINT | 19 | sim | Método existente | 1 | Forma de pagamento | FK → metodo_pagamento.id | interna |
| `pedido_id` | BIGINT | 19 | sim | Pedido existente | 120 | Pedido | FK → pedido.id | interna |
| `usuario_id` | BIGINT | 19 | sim | Usuário existente | 2 | Quem registrou | FK → usuario.id | interna |

### `tem_na_festa.historico_status_pedido`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 301 | Identificador | PK | interna |
| `data_alteracao` | DATETIME | 19 | sim | Horário de São Paulo | 2026-10-29 08:00:00 | Quando mudou | | interna |
| `observacao` | TEXT | 65535 | não | Texto livre | Sinal recebido | Observação | | interna |
| `status_producao` | VARCHAR(50) | 50 | sim | Os mesmos valores de `pedido.status_producao`; padrão RASCUNHO | EM_PRODUCAO | Novo status | | interna |
| `pedido_id` | BIGINT | 19 | sim | Pedido existente | 120 | Pedido | FK → pedido.id | interna |
| `usuario_id` | BIGINT | 19 | sim | Usuário existente | 2 | Quem alterou | FK → usuario.id | interna |

### `tem_na_festa.produto`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 12 | Identificador; é o `produto_id` da base dos produtos | PK | interna |
| `nome` | VARCHAR(100) | 100 | sim | Nome do produto cadastrado no sistema | Bolo de pote | Nome do produto | | interna |
| `descricao` | TEXT | 65535 | não | Texto livre | Bolo de chocolate com brigadeiro | Descrição | | interna |
| `preco_venda` | DECIMAL(10,2) | 10,2 | sim | Maior ou igual a zero | 12.50 | Preço | | interna |
| `is_ativo` | BOOLEAN | 1 | não | Padrão verdadeiro; só ativos vão para a coleta | 1 | Produto ativo | | interna |
| `is_deletado` | BOOLEAN | 1 | sim | Padrão falso | 0 | Excluído | | interna |

### `tem_na_festa.item_pedido`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 540 | Identificador | PK | interna |
| `pedido_id` | BIGINT | 19 | sim | Pedido existente | 120 | Pedido | FK → pedido.id | interna |
| `produto_id` | BIGINT | 19 | sim | Produto existente e ativo na criação | 12 | Produto | FK → produto.id | interna |
| `quantidade` | BIGINT | 19 | sim | Maior que zero | 20 | Quantidade | | interna |
| `preco_unitario` | DECIMAL(10,2) | 10,2 | sim | Maior ou igual a zero | 12.50 | Preço na hora do pedido | | interna |
| `acrescimo` | DECIMAL(10,2) | 10,2 | sim | Padrão 0.00; maior ou igual a zero | 5.00 | Acréscimo cobrado no item (script do banco v1.0.1) | | interna |
| `observacao_item` | TEXT | 65535 | não | Texto livre | Sem lactose | Observação do item | | interna |

### `tem_na_festa.lembrete`

| Campo | Tipo | Tamanho | Obrigatório | Domínio e regra de validação | Exemplo real | Descrição | Chave | Sensibilidade |
|---|---|---|---|---|---|---|---|---|
| `id` | BIGINT | 19 | sim | Gerado pelo banco | 9 | Identificador | PK | interna |
| `descricao` | TEXT | 65535 | sim | Texto livre | Comprar formas de cupcake | Lembrete | | interna |
| `data_criacao` | DATE | 10 | sim | `YYYY-MM-DD` | 2026-10-28 | Criação | | interna |
| `data_limite` | DATE | 10 | sim | Igual ou depois de `data_criacao` | 2026-11-05 | Prazo | | interna |
| `usuario_id` | BIGINT | 19 | sim | Usuário existente | 2 | Dono do lembrete | FK → usuario.id | interna |

**Colunas criadas pelo backend fora do script.** O backend roda com `ddl-auto=update` (05, A4) e acrescenta colunas que o script da tag não tem: `pedido.versao`, `pagamento.chave_idempotencia` e `pagamento.assinatura_requisicao` (`pedido.desconto_pedido` e `item_pedido.acrescimo` passaram para o script na tag `v1.0.1`). Elas não entram na conferência automática, que segue o script; quando o script do `TEM-NA-FESTA-database` as incorporar numa tag nova, entram aqui junto com a mudança do `db_schema_ref`.
