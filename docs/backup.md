# Backup do Postgres (opcional)

O backup do Postgres é **opcional** e fica no profile `backup`. Sem esse
profile a stack sobe exatamente igual, sem nenhum serviço a mais.

O serviço `backup` (pasta [`backup/`](../backup/)):

- roda `pg_dump` no horário de `BACKUP_SCHEDULE` (formato cron, no fuso
  `TIMEZONE`; padrão todo dia às 03:00);
- grava o dump já comprimido (formato custom do `pg_dump`) no volume
  `postgres_backups`, com nome `n8n-AAAAMMDD-HHMMSS.dump`;
- apaga do volume os dumps com mais de `BACKUP_KEEP_DAYS` dias (padrão 7);
- se `BACKUP_REMOTE_BUCKET` estiver preenchido, envia cada dump para um bucket
  S3 compatível com [rclone](https://rclone.org/s3/): **AWS S3** ou **Google
  Cloud Storage** (pela interoperabilidade S3, com chave HMAC). Tudo vem do
  `.env`; nenhuma chave fica no repositório.

A imagem é construída a partir de `postgres:16.10-alpine` (mesma versão do
banco) com o binário do `rclone/rclone:1.71.0`. Ao atualizar o Postgres no
`docker-compose.yml`, atualize também `backup/Dockerfile`.

> O backup do banco **não** inclui a `N8N_ENCRYPTION_KEY`. Sem ela as
> credenciais restauradas não abrem: guarde a chave num cofre de senhas.

## Como ligar

No `.env`:

```bash
COMPOSE_PROFILES=tunnel,backup
BACKUP_SCHEDULE=0 3 * * *     # todo dia às 03:00
BACKUP_KEEP_DAYS=7
```

Depois:

```bash
docker compose up -d                 # constrói a imagem do backup na 1ª vez
docker compose logs backup           # mostra o agendamento e se o remoto está ligado
docker compose exec backup backup    # faz um backup agora, para testar
docker compose exec backup restore --listar
```

Para copiar um dump para fora da VM:
`docker compose cp backup:/backups/n8n-AAAAMMDD-HHMMSS.dump .`

## Enviar para AWS S3

1. Crie um bucket (de preferência com versionamento e bloqueio de acesso
   público) e um usuário IAM com permissão só nesse bucket
   (`s3:PutObject`, `s3:GetObject`, `s3:ListBucket`, `s3:DeleteObject`).
2. No `.env`:

   ```bash
   BACKUP_REMOTE_BUCKET=meu-bucket/n8n
   BACKUP_REMOTE_PROVIDER=AWS
   BACKUP_REMOTE_ENDPOINT=
   BACKUP_REMOTE_REGION=sa-east-1
   BACKUP_REMOTE_ACCESS_KEY_ID=<access key do usuário IAM>
   BACKUP_REMOTE_SECRET_ACCESS_KEY=<secret key do usuário IAM>
   ```

## Enviar para Google Cloud Storage

1. Crie um bucket e uma conta de serviço com papel "Storage Object Admin"
   só nesse bucket.
2. Em Cloud Storage → Configurações → **Interoperabilidade**, crie uma
   **chave HMAC** para essa conta de serviço.
3. No `.env`:

   ```bash
   BACKUP_REMOTE_BUCKET=meu-bucket/n8n
   BACKUP_REMOTE_PROVIDER=GCS
   BACKUP_REMOTE_ENDPOINT=https://storage.googleapis.com
   BACKUP_REMOTE_REGION=
   BACKUP_REMOTE_ACCESS_KEY_ID=<access id da chave HMAC>
   BACKUP_REMOTE_SECRET_ACCESS_KEY=<secret da chave HMAC>
   ```

Nos dois casos, rode `docker compose up -d` e depois
`docker compose exec backup backup`: o log deve terminar em
"envio remoto concluído". Os dumps remotos com mais de
`BACKUP_REMOTE_KEEP_DAYS` dias são apagados (vazio = igual a
`BACKUP_KEEP_DAYS`; use `0` para deixar a limpeza com a regra de ciclo de vida
do bucket). Se o envio falhar, o dump local continua guardado e o erro aparece
em `docker compose logs backup`.

## Como restaurar

O comando `restore` (script [`backup/restore.sh`](../backup/restore.sh)) recebe o
nome do dump e o banco de destino. Se o dump não estiver no volume local e o
remoto estiver configurado, ele baixa do bucket.

**Testar um backup sem mexer no n8n** (restaura num banco descartável):

```bash
docker compose exec backup restore --listar
docker compose exec backup restore n8n-AAAAMMDD-HHMMSS.dump n8n_teste
docker compose exec backup psql -d n8n_teste -c 'SELECT count(*) FROM workflow_entity'
docker compose exec backup dropdb n8n_teste    # apaga o banco de teste
```

**Restaurar o banco do n8n de verdade** (apaga o banco atual e põe o dump no
lugar):

```bash
docker compose stop n8n-main n8n-webhook n8n-worker-1 n8n-worker-2
docker compose exec backup restore n8n-AAAAMMDD-HHMMSS.dump n8n --substituir
docker compose up -d
```

Troque `n8n` pelo valor de `POSTGRES_DB`. O `restore` se recusa a apagar um
banco que já existe sem `--substituir`, e se recusa a substituir um banco com
conexões abertas (n8n ainda rodando). Se o serviço `backup` não estiver no ar,
use `docker compose run --rm backup restore ...` no lugar de `exec`.

Para trazer para a VM um dump guardado em outro lugar:
`docker compose cp ./n8n-AAAAMMDD-HHMMSS.dump backup:/backups/`.
