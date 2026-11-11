#!/bin/sh
# Restaura um dump gerado pelo serviço de backup.
#
# Uso:
#   restore <arquivo.dump> <banco-destino> [--substituir]
#   restore --listar
#
#   <arquivo.dump>  nome de um arquivo em /backups (ou caminho absoluto).
#                   Se não existir localmente e o remoto estiver configurado,
#                   é baixado de remoto:$BACKUP_REMOTE_BUCKET.
#   <banco-destino> banco que vai receber os dados. Se não existir, é criado.
#   --substituir    necessário quando o banco já existe: ele é APAGADO e
#                   recriado. Pare antes os processos n8n que usam o banco.
#
# Exemplos (veja o README):
#   docker compose run --rm backup restore --listar
#   docker compose run --rm backup restore n8n-20261111-030000.dump n8n_teste
set -eu

DIR=/backups
BUCKET="${BACKUP_REMOTE_BUCKET:-}"

uso() { sed -n '4,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
log() { echo "restore: $*"; }

if [ "${1:-}" = "--listar" ]; then
    echo "Dumps locais ($DIR):"
    ls -1t "$DIR"/*.dump 2>/dev/null | xargs -r -n1 basename || true
    if [ -n "$BUCKET" ]; then
        echo "Dumps remotos (remoto:$BUCKET):"
        rclone lsf "remoto:$BUCKET" --include '*.dump' --max-depth 1
    fi
    exit 0
fi

[ $# -ge 2 ] || uso
ARQUIVO="$1"
BANCO="$2"
SUBSTITUIR="${3:-}"
[ -z "$SUBSTITUIR" ] || [ "$SUBSTITUIR" = "--substituir" ] || uso

case "$BANCO" in
    *[!A-Za-z0-9_]*|"") log "ERRO: nome de banco inválido: '$BANCO' (use letras, números e _)"; exit 2 ;;
esac

case "$ARQUIVO" in
    /*) CAMINHO="$ARQUIVO" ;;
    *)  CAMINHO="$DIR/$ARQUIVO" ;;
esac

if [ ! -f "$CAMINHO" ]; then
    if [ -n "$BUCKET" ]; then
        log "baixando $ARQUIVO de remoto:$BUCKET"
        rclone copyto "remoto:$BUCKET/$(basename "$ARQUIVO")" "$CAMINHO" --s3-no-check-bucket
    else
        log "ERRO: arquivo não encontrado: $CAMINHO"; exit 1
    fi
fi

# Valida o dump antes de mexer em qualquer banco.
pg_restore --list "$CAMINHO" > /dev/null

# Comandos administrativos rodam no banco de manutenção "postgres".
psql_adm() { psql -X -v ON_ERROR_STOP=1 -d postgres -Atc "$1"; }

EXISTE=$(psql_adm "SELECT 1 FROM pg_database WHERE datname = '$BANCO'")
if [ "$EXISTE" = "1" ]; then
    if [ "$SUBSTITUIR" != "--substituir" ]; then
        log "ERRO: o banco '$BANCO' já existe. Para apagá-lo e restaurar por cima, repita com --substituir"
        exit 1
    fi
    CONEXOES=$(psql_adm "SELECT count(*) FROM pg_stat_activity WHERE datname = '$BANCO' AND pid <> pg_backend_pid()")
    if [ "$CONEXOES" != "0" ]; then
        log "ERRO: há $CONEXOES conexão(ões) abertas em '$BANCO'. Pare o n8n antes:"
        log "  docker compose stop n8n-main n8n-webhook n8n-worker-1 n8n-worker-2"
        exit 1
    fi
    log "apagando o banco existente '$BANCO'"
    dropdb "$BANCO"
fi

log "criando o banco '$BANCO'"
createdb --template=template0 "$BANCO"

log "restaurando $CAMINHO em '$BANCO'"
pg_restore --dbname="$BANCO" --no-owner --no-acl --exit-on-error "$CAMINHO"

TABELAS=$(psql -X -d "$BANCO" -Atc "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'")
log "concluído: $TABELAS tabela(s) em '$BANCO'"
