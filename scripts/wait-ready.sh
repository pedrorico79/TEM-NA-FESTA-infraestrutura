#!/usr/bin/env bash
# Acompanha a subida do ambiente pelo bucket de artefatos (04, seção 8).
#
# Uso: scripts/wait-ready.sh <env> <bucket> <região> <nós> [bastion] [--once]
#   <nós>     hostnames do Swarm separados por vírgula (devem chegar a joined)
#   [bastion] hostname do bastion (deve chegar a ready); "-" se não houver
#   --once    só mostra a situação atual e sai (usado pelo infra status)
# Espera até 25 minutos: cada nó em joined (bastion em ready) e
# status/converge.json do manifesto indicado por READY em ready, com Redis ok.
# Um nó em failed, ou a convergência atual em degraded, encerra a espera na hora.
# Saída: 0 pronto; 3 tempo esgotado ou ambiente no ar mas não pronto.
set -euo pipefail

INFRA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=scripts/lib/common.sh
source "$INFRA_ROOT/scripts/lib/common.sh"

ENV_NAME="${1:?ambiente}" BUCKET="${2:?bucket}" REGION="${3:?região}" NODES="${4:?nós}"
BASTION="${5:--}"
ONCE=0
[[ "${6:-}" == --once || "${5:-}" == --once ]] && ONCE=1
[[ "$BASTION" == --once ]] && BASTION="-"
TIMEOUT="${TNF_WAIT_TIMEOUT:-1500}" # 25 min (04, seção 8)
INTERVAL="${TNF_WAIT_INTERVAL:-15}"
SILENT_MAX="${TNF_WAIT_SILENT:-900}" # 15 min sem nenhum status do nó = falha (04, S6)

s3_json() { aws s3 cp "s3://$BUCKET/$1" - --region "$REGION" 2>/dev/null || true; }

# jget <json> <filtro> <padrão>: campo do JSON, ou o padrão se o JSON estiver vazio.
jget() {
  local v=""
  [[ -n "$1" ]] && v="$(jq -r "$2 // empty" <<<"$1" 2>/dev/null || true)"
  printf '%s' "${v:-$3}"
}

# check: imprime a situação e define READY_ALL, FAILED_MSG e CONVERGE_STATE.
check() {
  READY_ALL=1 FAILED_MSG=""
  local host want doc state step msg expected_manifest current_manifest redis_state
  for host in ${NODES//,/ } ${BASTION/#-/}; do
    want=joined
    [[ "$host" == "$BASTION" ]] && want=ready
    doc="$(s3_json "status/nodes/$host.json")"
    state="$(jget "$doc" .state aguardando)"
    step="$(jget "$doc" .step "")"
    msg="$(jget "$doc" .message "")"
    printf '  %-32s %-11s %s\n' "$host" "$state" "${step:+($step) }$msg"
    if [[ "$state" == failed ]]; then
      FAILED_MSG="o nó $host falhou na etapa $step: $msg. Veja /var/log/tnf-bootstrap.log no nó (infra ssh $ENV_NAME ${host##*-"$ENV_NAME"-})."
    elif [[ -z "$doc" && "$ONCE" -eq 0 ]] && (($(date +%s) - start >= SILENT_MAX)); then
      # Sem nenhum status: o nó não conseguiu instalar o AWS CLI ou baixar o
      # node-bootstrap.sh. Pode ser falta de rota (NAT; 04, S6), mas também uma
      # fonte de download fora do ar (a loja do snap em 12/11/2026): o console
      # da instância mostra qual foi.
      FAILED_MSG="o nó $host não deu nenhum sinal em $((SILENT_MAX / 60)) minutos: não conseguiu instalar o AWS CLI ou baixar o node-bootstrap.sh do bucket. Veja o motivo no console da instância (aws ec2 get-console-output --latest --output text --instance-id <id>) ou em /var/log/tnf-bootstrap.log no nó; se o erro for de conexão, confira também a rota da NAT da subnet dele."
    fi
    [[ "$state" == "$want" ]] || READY_ALL=0
  done
  expected_manifest="$(s3_json READY)"
  doc="$(s3_json status/converge.json)"
  current_manifest="$(jget "$doc" .manifest_hash "")"
  if [[ -z "$expected_manifest" || "$current_manifest" != "$expected_manifest" ]]; then
    CONVERGE_STATE=aguardando
    CONVERGE_MSG="aguardando a convergência do manifesto indicado por READY"
    doc=""
  else
    CONVERGE_STATE="$(jget "$doc" .state aguardando)"
    CONVERGE_MSG="$(jget "$doc" .message "")"
    redis_state="$(jget "$doc" .services.redis.state "")"
    if [[ "$CONVERGE_STATE" == ready && "$redis_state" != ok ]]; then
      CONVERGE_STATE=waiting
      if [[ -z "$redis_state" ]]; then
        CONVERGE_MSG="o convergente ainda não informou o Redis. Confira a versão instalada em todos os managers."
      else
        CONVERGE_MSG="aguardando a réplica saudável de Redis"
      fi
    fi
  fi
  printf '  %-32s %-11s %s\n' "convergência" "$CONVERGE_STATE" "$CONVERGE_MSG"
  # Serviços (04, seção 7, passo 9; 07, seção 5.2): situação, réplicas e imagem
  # em execução; um failed_tag vem em destaque, com o que fazer.
  if [[ -n "$doc" ]]; then
    jq -r '(.services // {}) | to_entries[] |
      "  \("serviço " + .key | .[0:32] | . + " " * (32 - length)) \(.value.state | . + " " * (11 - length)) \(if .value.state == "off" then "desligado" else "\(.value.running)/\(.value.desired) \(.value.image)" end)"
      + (if .value.state == "failed_tag" then "\n  >>> \(.value.message)" else "" end)' \
      <<<"$doc" 2>/dev/null || true
  fi
  [[ "$CONVERGE_STATE" == ready ]] || READY_ALL=0
}

start="$(date +%s)"
while :; do
  echo "== situação do ambiente $ENV_NAME ($(date +%H:%M:%S))"
  check
  if [[ "$READY_ALL" -eq 1 ]]; then
    say_ok "ambiente $ENV_NAME pronto."
    exit "$EXIT_OK"
  fi
  if [[ -n "$FAILED_MSG" ]]; then
    die "$EXIT_TIMEOUT" "$FAILED_MSG"
  fi
  if [[ "$CONVERGE_STATE" == degraded ]]; then
    die "$EXIT_TIMEOUT" "o ambiente está no ar, mas degradado: $CONVERGE_MSG"
  fi
  if [[ "$ONCE" -eq 1 ]]; then
    exit "$EXIT_TIMEOUT"
  fi
  if (($(date +%s) - start >= TIMEOUT)); then
    die "$EXIT_TIMEOUT" "o ambiente não ficou pronto em $((TIMEOUT / 60)) minutos. Veja acima qual nó ou etapa não chegou ao fim e confira /var/log/tnf-bootstrap.log no nó."
  fi
  sleep "$INTERVAL"
done
