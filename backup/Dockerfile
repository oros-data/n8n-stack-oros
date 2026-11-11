# Imagem do serviço opcional de backup (profile "backup").
#
# Base: a MESMA imagem do Postgres da stack, para que pg_dump/pg_restore
# tenham a mesma versão do servidor. Ao atualizar o Postgres no
# docker-compose.yml, atualize esta linha junto.
# O rclone (envio para S3/GCS) vem copiado da imagem oficial, também com
# versão fixa; o binário é estático e roda no Alpine sem dependências.
FROM rclone/rclone:1.71.0 AS rclone

FROM postgres:16.10-alpine

COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
# O remote "remoto" vem só de variáveis RCLONE_CONFIG_REMOTO_*; o arquivo
# vazio evita o aviso "config file not found" nos logs.
RUN mkdir -p /root/.config/rclone && touch /root/.config/rclone/rclone.conf
COPY --chmod=0755 entrypoint.sh /usr/local/bin/backup-entrypoint
COPY --chmod=0755 backup.sh /usr/local/bin/backup
COPY --chmod=0755 restore.sh /usr/local/bin/restore

VOLUME /backups
ENTRYPOINT ["backup-entrypoint"]
CMD ["agendar"]
