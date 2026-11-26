#!/usr/bin/env bash
# Funções usadas pelos outros scripts.

IMAGEM="${IMAGEM:-alpine:3.20}"

log() {
  printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

erro() {
  log "ERRO: $*" >&2
}

precisa() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || { erro "comando '$cmd' não encontrado"; exit 2; }
  done
}

# Carrega variáveis de um arquivo de configuração, se existir.
carregar_config() {
  local arquivo="${CONFIG:-/etc/docker-backup.conf}"
  if [[ -f "$arquivo" ]]; then
    # shellcheck source=/dev/null
    source "$arquivo"
  fi
}
