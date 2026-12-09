# Alexa "Tem na Festa"

Echo → Alexa → Lambda `tnf-<env>-alexa` (na VPC) → RDS (usuário `tnf_alexa`, só SELECT).
Perguntas livres que as regras não entendem vão para o Ollama numa EC2 privada.

## Configuração (uma vez)

1. Em developer.amazon.com/alexa/console/ask, abra sua skill (ou crie uma: Custom, português (BR), "Provision your own").
2. Copie o **Skill ID** (`amzn1.ask.skill...`) para `alexa_skill_id` em `envs/dev/terraform.tfvars` e, para usar em produção, também em `envs/prod/terraform.tfvars`. Nos passos 4 e 5, troque `dev` por `prod`; o Endpoint da skill aponta para um ambiente por vez.
3. Em *Interaction Model → JSON Editor*, cole `alexa/interaction-model/pt-BR.json` (substitui o modelo atual). Salve e faça **Build**.
4. Rode `./infra up dev`. No fim aparece a linha `Alexa: arn:aws:lambda:...`.
5. Em *Endpoint*, escolha **AWS Lambda ARN**, cole o ARN em *Default Region* e salve.
6. Na aba *Test*, escolha **Development**.

O ARN não muda entre `infra down` e `infra up` (mesma conta, região e ambiente).
Se o ambiente `dev` já estava no ar, faça `infra down` e `infra up`: os scripts dos nós só valem em nós novos.

## Como perguntar

Diga "Alexa, abrir tem na festa" e comece cada pergunta com **quero saber**,
**me diga**, **me fale**, **quais**, **quantos**, **o que tem na festa sobre**, **pergunta** ou **você sabe**. O resto é livre:

- quero saber o que falta entregar nos próximos 7 dias
- me diga se a Maria Silva já pagou
- me fale onde o José mora

Todas passam pelo Ollama. As regras só entram se ele falhar ou não reconhecer.
No log, `origem=llm` ou `origem=regras` mostra quem entendeu.

## Quando algo dá errado

- Logs: CloudWatch, grupo `/aws/lambda/tnf-<env>-alexa`.
- "Não consegui consultar o banco": confira `./infra status dev`.
- LLM: leva alguns minutos para baixar o modelo; log em `/var/log/tnf-alexa-llm.log` na EC2 (acesso pelo bastion).
- `infra down` pode demorar bem mais: a AWS é lenta para remover as interfaces de rede de Lambda em VPC.
- A EC2 da LLM conta no limite de 9 instâncias do laboratório: dev e prod juntos passam dele (use `alexa_llm_enabled = false` em um).
