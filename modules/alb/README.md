# `modules/alb/`

ALB público nas subnets públicas das duas AZs, listener HTTP 80 e target group com todos os nós web na porta 80 (verificação `GET /` esperando 200). A regra `/grafana*` encaminha para a porta 3000 do último nó app existente, onde o Grafana usa a rede host para acessar as credenciais IMDSv2. A regra de segurança aceita essa porta apenas do ALB. Saídas: DNS do sistema e URL `/grafana/`, impressos por `infra up`. Referência: 02, seção 5; 06, seção 6.1; 08, seção 3.
