#!/usr/bin/env bash
# Teste de ponta a ponta com o Docker de verdade: backup, restauração, retenção e verificação.
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
VOL="teste_backup_$$"
VOL2="teste_restaurado_$$"
IMG="alpine:3.20"
export DESTINO="$TMP/backups" CONFIG=/dev/null

passou=0

deve_passar() {
  local descricao="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "  ok      $descricao"; passou=$((passou + 1))
  else
    echo "  FALHOU  $descricao"; exit 1
  fi
}

deve_falhar() {
  local descricao="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "  FALHOU  $descricao"; exit 1
  else
    echo "  ok      $descricao"; passou=$((passou + 1))
  fi
}

backups_de() {
  find "$DESTINO" -maxdepth 1 -name "${1}_*.tar.gz" | sort
}

limpar() {
  docker rm -f "usa_$VOL" >/dev/null 2>&1 || true
  docker volume rm -f "$VOL" "$VOL2" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap limpar EXIT

echo "Preparando volume de teste"
docker volume create "$VOL" >/dev/null
docker run --rm -v "$VOL:/d" "$IMG" sh -c 'mkdir -p /d/sub && echo "dados importantes" > /d/a.txt && echo "outro" > /d/sub/b.txt'

echo "1. backup e restauração"
deve_passar "faz o backup" "$RAIZ/scripts/backup-volumes.sh" "$VOL"
arquivo="$(backups_de "$VOL" | head -1)"
deve_passar "gera o .tar.gz e o .sha256" test -f "$arquivo" -a -f "$arquivo.sha256"
deve_passar "restaura em outro volume" "$RAIZ/scripts/restaurar-volume.sh" "$arquivo" "$VOL2" --sim
conteudo="$(docker run --rm -v "$VOL2:/d:ro" "$IMG" sh -c 'cat /d/a.txt /d/sub/b.txt')"
deve_passar "conteúdo restaurado igual ao original" test "$conteudo" = $'dados importantes\noutro'

echo "2. restaurar troca o conteúdo antigo do volume"
docker run --rm -v "$VOL2:/d" "$IMG" sh -c 'echo lixo > /d/sobra.txt'
deve_passar "restaura de novo" "$RAIZ/scripts/restaurar-volume.sh" "$arquivo" "$VOL2" --sim
deve_passar "arquivo que não estava no backup sumiu" docker run --rm -v "$VOL2:/d:ro" "$IMG" test ! -e /d/sobra.txt

echo "3. proteções da restauração"
deve_falhar "exige --sim" "$RAIZ/scripts/restaurar-volume.sh" "$arquivo" "$VOL2"
cp "$arquivo" "$TMP/corrompido.tar.gz"
sed "s/$(basename "$arquivo")/corrompido.tar.gz/" "$arquivo.sha256" > "$TMP/corrompido.tar.gz.sha256"
echo "x" >> "$TMP/corrompido.tar.gz"
deve_falhar "recusa checksum diferente" "$RAIZ/scripts/restaurar-volume.sh" "$TMP/corrompido.tar.gz" "$VOL2" --sim
docker run -d --name "usa_$VOL" -v "$VOL2:/d" "$IMG" sleep 60 >/dev/null
deve_falhar "recusa volume em uso" "$RAIZ/scripts/restaurar-volume.sh" "$arquivo" "$VOL2" --sim
docker rm -f "usa_$VOL" >/dev/null

echo "4. retenção"
for _ in 1 2 3; do
  sleep 1
  RETENCAO=2 "$RAIZ/scripts/backup-volumes.sh" "$VOL" >/dev/null
done
deve_passar "mantém só os 2 mais novos" test "$(backups_de "$VOL" | wc -l)" -eq 2
deve_falhar "falha com volume inexistente" "$RAIZ/scripts/backup-volumes.sh" volume_que_nao_existe

echo "5. verificação de serviços"
deve_falhar "acusa container ausente" env CONTAINERS="container_que_nao_existe" DISCO_MAX=100 "$RAIZ/scripts/verificar-servicos.sh"
docker run -d --name "usa_$VOL" "$IMG" sleep 60 >/dev/null
deve_passar "container rodando passa" env CONTAINERS="usa_$VOL" DISCO_MAX=100 "$RAIZ/scripts/verificar-servicos.sh"
deve_falhar "acusa disco acima do limite" env DISCO_MAX=0 "$RAIZ/scripts/verificar-servicos.sh"

echo "Todos os $passou testes passaram"
