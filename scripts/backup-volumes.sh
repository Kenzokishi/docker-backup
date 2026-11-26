#!/usr/bin/env bash
# Faz backup de volumes do Docker em arquivos .tar.gz, com checksum e limpeza dos antigos.
#
# Uso:
#   backup-volumes.sh [volume ...]           volumes informados
#   backup-volumes.sh --projeto n8nwaha      todos os volumes de um projeto do docker compose
#   backup-volumes.sh --todos                todos os volumes
#
# Variáveis: DESTINO (padrão /var/backups/docker), RETENCAO (quantos backups manter por volume, padrão 7)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/comum.sh
source "$DIR/comum.sh"
carregar_config

DESTINO="${DESTINO:-/var/backups/docker}"
RETENCAO="${RETENCAO:-7}"

uso() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

listar_volumes() {
  case "${1:-}" in
    --todos)   docker volume ls -q ;;
    --projeto) [[ -n "${2:-}" ]] || uso
               docker volume ls -q --filter "label=com.docker.compose.project=$2" ;;
    "")        uso ;;
    *)         printf '%s\n' "$@" ;;
  esac
}

backup_de() {
  local volume="$1" carimbo arquivo
  if ! docker volume inspect "$volume" >/dev/null 2>&1; then
    erro "volume '$volume' não existe"
    return 1
  fi
  carimbo="$(date '+%Y%m%d-%H%M%S')"
  arquivo="${volume}_${carimbo}.tar.gz"

  # O volume é montado só para leitura num container descartável.
  docker run --rm \
    -v "${volume}:/dados:ro" \
    -v "${DESTINO}:/backup" \
    "$IMAGEM" tar -czf "/backup/${arquivo}" -C /dados .

  (cd "$DESTINO" && sha256sum "$arquivo" > "${arquivo}.sha256")
  log "ok: $volume -> $DESTINO/$arquivo ($(du -h "$DESTINO/$arquivo" | cut -f1))"
}

limpar_antigos() {
  local volume="$1" antigos
  # Os nomes têm data e hora, então a ordem alfabética é a ordem de criação.
  mapfile -t antigos < <(find "$DESTINO" -maxdepth 1 -name "${volume}_*.tar.gz" -printf '%f\n' | sort -r | tail -n "+$((RETENCAO + 1))")
  for arquivo in "${antigos[@]}"; do
    rm -f "$DESTINO/$arquivo" "$DESTINO/$arquivo.sha256"
    log "removido backup antigo: $arquivo"
  done
}

main() {
  precisa docker sha256sum
  [[ "$RETENCAO" =~ ^[0-9]+$ && "$RETENCAO" -ge 1 ]] || { erro "RETENCAO precisa ser um número maior que zero"; exit 1; }
  mkdir -p "$DESTINO"

  local volumes falhas=0
  mapfile -t volumes < <(listar_volumes "$@")
  if [[ ${#volumes[@]} -eq 0 ]]; then
    erro "nenhum volume encontrado"
    exit 1
  fi

  for v in "${volumes[@]}"; do
    if backup_de "$v"; then
      limpar_antigos "$v"
    else
      falhas=$((falhas + 1))
    fi
  done

  if [[ $falhas -gt 0 ]]; then
    erro "$falhas volume(s) com falha"
    exit 1
  fi
  log "backup concluído: ${#volumes[@]} volume(s)"
}

main "$@"
