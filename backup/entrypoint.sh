#!/bin/sh
# Ponto de entrada do serviço de backup.
#   agendar (padrão)  -> roda "backup" no horário de BACKUP_SCHEDULE (cron)
#   qualquer outro    -> executa o comando (ex.: backup, restore, listar, sh)
set -eu

if [ "${1:-agendar}" != "agendar" ]; then
    exec "$@"
fi

: "${BACKUP_SCHEDULE:=0 3 * * *}"

# O crond do BusyBox não repassa o ambiente do contêiner para os jobs:
# grava as variáveis num arquivo legível só pelo root e o job carrega esse
# arquivo. Fica em /run (memória do contêiner), nunca no volume de backups.
umask 077
export -p > /run/backup.env

mkdir -p /etc/crontabs
# A saída do job vai para o stdout do PID 1, ou seja, para "docker compose logs".
printf '%s . /run/backup.env; /usr/local/bin/backup > /proc/1/fd/1 2>&1\n' \
    "$BACKUP_SCHEDULE" > /etc/crontabs/root

echo "backup: agendado com BACKUP_SCHEDULE='$BACKUP_SCHEDULE' (fuso ${TZ:-UTC}), retenção ${BACKUP_KEEP_DAYS:-7} dia(s)"
if [ -n "${BACKUP_REMOTE_BUCKET:-}" ]; then
    echo "backup: envio remoto LIGADO -> ${RCLONE_CONFIG_REMOTO_PROVIDER:-?}:${BACKUP_REMOTE_BUCKET}"
else
    echo "backup: envio remoto DESLIGADO (BACKUP_REMOTE_BUCKET vazio); dumps só no volume local"
fi

if [ "${BACKUP_ON_START:-false}" = "true" ]; then
    /usr/local/bin/backup || echo "backup: o backup inicial falhou; o agendamento continua"
fi

exec crond -f -l 8 -c /etc/crontabs
