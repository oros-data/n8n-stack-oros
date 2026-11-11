#!/bin/sh
set -eu

DIR=/backups
KEEP_DAYS="${BACKUP_KEEP_DAYS:-7}"
REMOTE_KEEP_DAYS="${BACKUP_REMOTE_KEEP_DAYS:-$KEEP_DAYS}"
BUCKET="${BACKUP_REMOTE_BUCKET:-}"

log() { echo "backup: $(date '+%Y-%m-%d %H:%M:%S') $*"; }

case "$KEEP_DAYS$REMOTE_KEEP_DAYS" in
    *[!0-9]*) log "ERRO: BACKUP_KEEP_DAYS/BACKUP_REMOTE_KEEP_DAYS devem ser números inteiros"; exit 2 ;;
esac

exec 9> /tmp/backup.lock
if ! flock -n 9; then
    log "outro backup já está rodando; saindo"
    exit 1
fi

mkdir -p "$DIR"
NOME="${PGDATABASE}-$(date +%Y%m%d-%H%M%S).dump"
PARCIAL="$DIR/.$NOME.parcial"
trap 'rm -f "$PARCIAL"' EXIT

log "iniciando dump do banco '$PGDATABASE' em $PGHOST"
pg_dump --format=custom --compress=6 --file="$PARCIAL"
pg_restore --list "$PARCIAL" > /dev/null
mv "$PARCIAL" "$DIR/$NOME"
log "dump pronto: $DIR/$NOME ($(du -h "$DIR/$NOME" | cut -f1))"

if [ "$KEEP_DAYS" -gt 0 ]; then
    find "$DIR" -maxdepth 1 -type f -name '*.dump' -mmin +$((KEEP_DAYS * 1440)) \
        -print -delete | sed 's/^/backup: apagado (local) /'
fi

if [ -z "$BUCKET" ]; then
    log "envio remoto desligado (BACKUP_REMOTE_BUCKET vazio)"
    exit 0
fi

log "enviando para remoto:$BUCKET"
rclone copy "$DIR/$NOME" "remoto:$BUCKET" --s3-no-check-bucket
if [ "$REMOTE_KEEP_DAYS" -gt 0 ]; then
    rclone delete "remoto:$BUCKET" --include '*.dump' --min-age "${REMOTE_KEEP_DAYS}d" --max-depth 1
fi
log "envio remoto concluído"
