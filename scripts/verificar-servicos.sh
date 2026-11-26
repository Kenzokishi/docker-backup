#!/usr/bin/env bash
# Verifica se os containers e sites estão de pé e se o disco tem espaço. Sai com código 1 se algo falhar.
#
# Variáveis (ou no arquivo de configuração):
#   CONTAINERS="n8n waha mysql"        containers que precisam estar rodando (e saudáveis, se tiverem healthcheck)
#   URLS="http://localhost:5678/healthz"  endereços que precisam responder 2xx ou 3xx
#   DISCO_MAX=85                         uso máximo do disco, em %, para o caminho em DISCO_CAMINHO (padrão /)
#   WEBHOOK_URL=...                      se definido, manda um POST com os problemas (por exemplo, um webhook do n8n)
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/comum.sh
source "$DIR/comum.sh"
carregar_config

CONTAINERS="${CONTAINERS:-}"
URLS="${URLS:-}"
DISCO_MAX="${DISCO_MAX:-85}"
DISCO_CAMINHO="${DISCO_CAMINHO:-/}"
WEBHOOK_URL="${WEBHOOK_URL:-}"

problemas=()

checar_containers() {
  local c estado saude
  for c in $CONTAINERS; do
    estado="$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)" || { problemas+=("container $c não existe"); continue; }
    if [[ "$estado" != "running" ]]; then
      problemas+=("container $c está $estado")
      continue
    fi
    saude="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$c")"
    if [[ -n "$saude" && "$saude" != "healthy" ]]; then
      problemas+=("container $c está $saude")
    fi
  done
}

checar_urls() {
  local url codigo
  for url in $URLS; do
    codigo="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url")" || codigo="000"
    if [[ ! "$codigo" =~ ^[23] ]]; then
      problemas+=("$url respondeu $codigo")
    fi
  done
}

checar_disco() {
  local uso
  uso="$(df -P "$DISCO_CAMINHO" | awk 'NR==2 {gsub("%", "", $5); print $5}')"
  if [[ "$uso" -ge "$DISCO_MAX" ]]; then
    problemas+=("disco em ${uso}% (limite ${DISCO_MAX}%)")
  fi
}

avisar() {
  [[ -n "$WEBHOOK_URL" ]] || return 0
  local texto json
  texto="$(hostname): $(printf '%s; ' "${problemas[@]}")"
  json="$(printf '{"texto": "%s"}' "${texto//\"/\\\"}")"
  curl -s --max-time 10 -X POST -H 'Content-Type: application/json' -d "$json" "$WEBHOOK_URL" >/dev/null \
    || erro "não consegui avisar pelo webhook"
}

main() {
  precisa df awk
  [[ -n "$CONTAINERS" ]] && { precisa docker; checar_containers; }
  [[ -n "$URLS" ]] && { precisa curl; checar_urls; }
  checar_disco

  if [[ ${#problemas[@]} -eq 0 ]]; then
    log "tudo ok"
    exit 0
  fi
  for p in "${problemas[@]}"; do erro "$p"; done
  avisar
  exit 1
}

main "$@"
