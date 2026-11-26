# docker-backup

[![CI](https://github.com/Kenzokishi/docker-backup/actions/workflows/ci.yml/badge.svg)](https://github.com/Kenzokishi/docker-backup/actions/workflows/ci.yml)

Scripts em Bash para fazer backup e restaurar volumes do Docker e para avisar quando um serviço cai. Fiz depois de migrar um servidor com n8n, WAHA e MySQL de uma máquina para outra: a migração foi toda na mão, volume por volume, e estes scripts deixam isso num comando só, rodando sozinho pelo cron.

## Scripts

### `backup-volumes.sh`

```bash
./scripts/backup-volumes.sh mysql_data n8n_data       # volumes informados
./scripts/backup-volumes.sh --projeto n8nwahalocal    # todos os volumes de um projeto do docker compose
./scripts/backup-volumes.sh --todos                   # todos os volumes
```

- Cada volume vira um `volume_AAAAMMDD-HHMMSS.tar.gz` em `DESTINO` (padrão `/var/backups/docker`), com um `.sha256` ao lado.
- O volume é montado **só para leitura** num container descartável do Alpine, então não precisa de nada instalado no host além do Docker.
- Mantém os `RETENCAO` backups mais novos de cada volume (padrão 7) e apaga os outros.
- Se algum volume falhar, os outros continuam e o script sai com código 1, para o cron ou o monitoramento perceberem.

### `restaurar-volume.sh`

```bash
./scripts/restaurar-volume.sh /var/backups/docker/mysql_data_20261126-030000.tar.gz mysql_data --sim
```

- Confere o checksum antes de mexer em qualquer coisa.
- Recusa restaurar num volume que está em uso por um container rodando.
- Troca todo o conteúdo do volume pelo do backup, por isso exige `--sim`.

### `verificar-servicos.sh`

```bash
CONTAINERS="n8n waha mysql" URLS="http://localhost:5678/healthz" ./scripts/verificar-servicos.sh
```

- Confere se cada container está rodando e, quando tem healthcheck, se está `healthy`.
- Confere se as URLs respondem 2xx ou 3xx e se o disco está abaixo de `DISCO_MAX`%.
- Se algo falhar, sai com código 1 e, se `WEBHOOK_URL` estiver definido, manda um POST com `{"texto": "..."}`. Eu aponto esse webhook para um workflow do n8n que me avisa no WhatsApp.

## Instalação num servidor

```bash
sudo git clone https://github.com/Kenzokishi/docker-backup /opt/docker-backup
sudo cp /opt/docker-backup/docker-backup.conf.example /etc/docker-backup.conf
sudo nano /etc/docker-backup.conf
sudo crontab -e    # use as linhas do cron.example
```

As variáveis podem vir do arquivo `/etc/docker-backup.conf` (ou outro, pela variável `CONFIG`) ou direto do ambiente.

## Testes

```bash
bash tests/teste-integracao.sh
```

O teste usa o Docker de verdade: cria um volume com arquivos, faz backup, restaura em outro volume e compara o conteúdo. Também confere que a restauração apaga o que não estava no backup, que ela recusa sem `--sim`, com checksum errado ou com o volume em uso, que a retenção mantém só os mais novos e que a verificação acusa container ausente e disco cheio. São 14 verificações. No GitHub Actions, o CI roda o ShellCheck e esse teste.

## Licença

MIT
