FROM rclone/rclone:1.71.0 AS rclone

FROM postgres:16.10-alpine

COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
RUN mkdir -p /root/.config/rclone && touch /root/.config/rclone/rclone.conf
COPY --chmod=0755 entrypoint.sh /usr/local/bin/backup-entrypoint
COPY --chmod=0755 backup.sh /usr/local/bin/backup
COPY --chmod=0755 restore.sh /usr/local/bin/restore

VOLUME /backups
ENTRYPOINT ["backup-entrypoint"]
CMD ["agendar"]
