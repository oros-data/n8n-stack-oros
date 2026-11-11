#!/bin/sh
set -eu

if [ "${1:-agendar}" != "agendar" ]; then
    exec "$@"
fi

: "${BACKUP_SCHEDULE:=0 3 * * *}"

umask 077
export -p > /run/backup.env

mkdir -p /etc/crontabs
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
