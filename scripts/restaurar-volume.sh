#!/usr/bin/env bash
# Restaura um backup .tar.gz para um volume do Docker.
#
# Uso:
#   restaurar-volume.sh <arquivo.tar.gz> <volume> --sim
#
# Confere o checksum antes. Se o volume existir, o conteúdo dele é APAGADO e trocado pelo do backup,
# por isso é preciso passar --sim. Pare os containers que usam o volume antes de restaurar.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/comum.sh
source "$DIR/comum.sh"

uso() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

main() {
  [[ $# -eq 3 && "$3" == "--sim" ]] || uso
  local arquivo volume pasta nome em_uso
  arquivo="$(realpath "$1")"
  volume="$2"
  pasta="$(dirname "$arquivo")"
  nome="$(basename "$arquivo")"

  precisa docker sha256sum
  [[ -f "$arquivo" ]] || { erro "arquivo não encontrado: $arquivo"; exit 1; }

  if [[ -f "${arquivo}.sha256" ]]; then
    (cd "$pasta" && sha256sum --quiet -c "${nome}.sha256") || { erro "checksum não confere, o arquivo pode estar corrompido"; exit 1; }
    log "checksum ok"
  else
    log "aviso: sem arquivo .sha256, restaurando sem conferir"
  fi

  em_uso="$(docker ps -q --filter "volume=${volume}")"
  if [[ -n "$em_uso" ]]; then
    erro "o volume '$volume' está em uso por container(s) rodando. Pare antes: docker stop $(echo "$em_uso" | tr '\n' ' ')"
    exit 1
  fi

  docker volume create "$volume" >/dev/null
  docker run --rm \
    -v "${volume}:/dados" \
    -v "${pasta}:/backup:ro" \
    "$IMAGEM" sh -c "find /dados -mindepth 1 -delete && tar -xzf '/backup/${nome}' -C /dados"

  log "ok: $nome restaurado em $volume"
}

main "$@"
