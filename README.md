# n8n-stack-oros

Stack n8n em modo fila (queue mode), em Docker Compose, para os alunos da Oros.
Feita para uma VM pequena (2 CPUs, 4 GB de RAM, Docker 29) e dimensionada para
**pelo menos 20 mil execuções e 100 mil eventos de webhook por mês**.

## Arquitetura

```
                 Internet
                    │  https://N8N_HOST/webhook/*
                    ▼
             ┌─────────────┐
             │ cloudflared │  (túnel de saída: nenhuma porta aberta na VM)
             └──────┬──────┘
                    ▼
             ┌─────────────┐   enfileira    ┌───────────────┐   executa   ┌──────────────┐
             │ n8n-webhook │ ─────────────► │ redis (fila)  │ ──────────► │ n8n-worker-1 │
             └─────────────┘                └───────────────┘             │ n8n-worker-2 │
                                                    ▲                     └──────┬───────┘
             ┌─────────────┐   agendamentos         │                            │
  SSH ─────► │  n8n-main   │ ───────────────────────┘                            │
 (127.0.0.1) │ UI + agenda │ ──────────────┐                                     │
             └─────────────┘               ▼                                     │
                                    ┌─────────────┐ ◄────────────────────────────┘
                                    │  postgres   │  workflows, credenciais, histórico
                                    └─────────────┘

  prometheus ──(coleta /metrics de todos os n8n)──► grafana (painel)  e  alertmanager (alertas)
```

| Serviço | Papel | Exposto |
|---|---|---|
| `n8n-main` | Editor (UI), API, agendamentos (Schedule Trigger). Não recebe webhooks de produção (`N8N_DISABLE_PRODUCTION_MAIN_PROCESS=true`). Roda as migrações do banco. | Só `127.0.0.1:5678` |
| `n8n-webhook` | Único caminho de entrada de eventos: recebe `/webhook/*`, coloca o job na fila e responde. | Só pelo túnel |
| `n8n-worker-1`, `n8n-worker-2` | Pegam jobs da fila e executam os workflows (5 de cada vez por worker). | Não |
| `postgres` | Banco do n8n. | Não |
| `redis` | **Fila** de trabalho (não é cache): persistência AOF ligada e `noeviction`, para nunca descartar jobs. | Não |
| `cloudflared` | Túnel Cloudflare até o `n8n-webhook`. Profile `tunnel`. | — |
| `prometheus` | Coleta métricas e avalia alertas. | Só `127.0.0.1:9090` |
| `grafana` | Painel "n8n - modo fila" já provisionado. | Só `127.0.0.1:3000` |
| `alertmanager` | Recebe os alertas (worker fora, processo fora, fila parada). | Só `127.0.0.1:9093` |
| `backup` | **Opcional** (profile `backup`): `pg_dump` agendado, com cópia opcional para AWS S3 ou GCS. Veja [Backup](#backup). | Não |

Pontos importantes:

- **Mesma `N8N_ENCRYPTION_KEY` em todos os processos n8n**, vinda do `.env`.
  Se um worker tiver chave diferente, ele não consegue abrir as credenciais.
- **Mesma versão de imagem em todos os processos n8n** (`n8nio/n8n:2.44.7`).
  Todas as imagens têm versão fixa (nada de `latest`).
- **A UI não fica pública.** O túnel aponta só para o `n8n-webhook`, que não
  serve o editor. A UI é acessada por túnel SSH (veja abaixo).
- **Limpeza automática do histórico**: execuções com mais de 7 dias são
  apagadas, com teto de 50 mil guardadas (`EXECUTIONS_DATA_MAX_AGE` e
  `EXECUTIONS_DATA_PRUNE_MAX_COUNT` no `.env`).
- **Dados binários no banco** (`N8N_DEFAULT_BINARY_DATA_MODE=database`): em
  modo fila os processos não compartilham disco, então arquivos recebidos em
  um webhook precisam ficar num lugar que o worker enxergue.
- **Ordem de subida** controlada por health checks: Postgres e Redis saudáveis
  → `n8n-main` (migrações) saudável → webhook e workers → cloudflared.

## Estrutura do repositório

```
docker-compose.yml                  # a stack inteira
.env.example                        # todas as variáveis, com valores de exemplo
config/prometheus/prometheus.yml    # alvos de coleta
config/prometheus/alerts.yml        # regras de alerta
config/alertmanager/alertmanager.yml
config/grafana/provisioning/        # datasource e provedor de dashboards
config/grafana/dashboards/n8n.json  # painel provisionado
docs/cloudflared.md                 # como configurar o túnel (só /webhook/*)
backup/                             # serviço opcional de backup (Dockerfile e scripts)
```

## Como subir

Pré-requisitos: Docker 29 com Compose, usuário no grupo `docker`, um domínio
na Cloudflare e um túnel criado (veja [docs/cloudflared.md](docs/cloudflared.md)).

1. Crie o `.env` a partir do exemplo e preencha **à mão** todos os valores:

   ```bash
   cp .env.example .env
   chmod 600 .env
   openssl rand -hex 32      # use em N8N_ENCRYPTION_KEY
   openssl rand -base64 24   # use em POSTGRES_PASSWORD e GRAFANA_ADMIN_PASSWORD
   openssl rand -hex 24      # use em REDIS_PASSWORD
   ```

   Guarde a `N8N_ENCRYPTION_KEY` num cofre de senhas: sem ela as credenciais
   salvas no n8n não podem ser lidas.

2. Confira a configuração e suba:

   ```bash
   docker compose config --quiet   # valida o arquivo e o .env
   docker compose up -d
   docker compose ps               # todos devem ficar "healthy"
   ```

   Com `COMPOSE_PROFILES=tunnel` no `.env` o cloudflared sobe junto. Para
   subir sem túnel (teste local), deixe `COMPOSE_PROFILES=` vazio.

3. Acesse as interfaces por túnel SSH a partir do seu computador:

   ```bash
   ssh -L 5678:127.0.0.1:5678 -L 3000:127.0.0.1:3000 \
       -L 9090:127.0.0.1:9090 -L 9093:127.0.0.1:9093 usuario@ip-da-vm
   ```

   - n8n: http://localhost:5678 (crie o usuário dono no primeiro acesso)
   - Grafana: http://localhost:3000 (pasta "n8n" → "n8n - modo fila")
   - Prometheus: http://localhost:9090 · AlertManager: http://localhost:9093

4. Teste um webhook: crie um workflow com o nó Webhook, **ative** o workflow e
   chame `https://N8N_HOST/webhook/<caminho>`. A URL de teste
   (`/webhook-test/...`) só funciona pela UI, via túnel SSH.

Para parar: `docker compose down` (os volumes com dados continuam).
`docker compose down -v` **apaga** banco, fila e métricas.

### Atualizar o n8n

Troque a versão em `x-n8n-image` no `docker-compose.yml` (vale para todos os
processos n8n de uma vez), leia as notas de versão e rode `docker compose up -d`.

## Monitoramento e alertas

O n8n expõe `/metrics` em todos os processos (`N8N_METRICS=true`); as métricas
de fila (`n8n_scaling_mode_queue_jobs_*`) saem do `n8n-main`. Alertas em
`config/prometheus/alerts.yml`:

| Alerta | Quando dispara |
|---|---|
| `N8nWorkerFora` | Um worker sem responder por 2 minutos. |
| `N8nProcessoFora` | `n8n-main` ou `n8n-webhook` sem responder por 2 minutos. |
| `N8nFilaParada` | Há jobs aguardando e nenhum foi concluído ou falhou em 10 minutos. |

O receptor `padrao` do AlertManager não envia nada para fora: os alertas
aparecem na UI dele. Para receber notificações, acrescente uma integração em
`config/alertmanager/alertmanager.yml` (por exemplo `email_configs` ou
`webhook_configs`), sem colocar senhas ou tokens no repositório.

## Memória (VM de 4 GB)

Cada serviço tem `mem_limit`, e cada processo n8n tem o heap do Node limitado
(`NODE_OPTIONS=--max-old-space-size`) abaixo do limite do contêiner, para que
um workflow pesado falhe com erro de memória antes de o kernel matar o contêiner.

| Serviço | Limite |
|---|---|
| postgres | 384 MB |
| redis | 160 MB (fila até 96 MB) |
| n8n-main | 576 MB |
| n8n-webhook | 448 MB |
| n8n-worker-1 / n8n-worker-2 | 640 MB cada |
| prometheus | 256 MB |
| grafana | 192 MB |
| alertmanager / cloudflared | 64 MB cada |
| **Total dos limites** | **~3,3 GB** |
| backup (opcional, profile `backup`) | 128 MB (total ~3,4 GB) |

Os limites são tetos: em uso normal a stack consome bem menos (medido na VM,
em repouso, com 2 workers: ~1,4 GB no total). Mesmo assim, a
VM tem pouca folga para o sistema operacional; evite rodar outras coisas nela.

## Como dimensionar

A meta (20 mil execuções e 100 mil webhooks por mês) é pequena em média:

- 100 mil webhooks / mês ≈ 3 300 por dia ≈ **2,3 por minuto**.
- 20 mil execuções / mês ≈ 670 por dia ≈ **0,5 por minuto**.

O problema real são os **picos** (uma campanha que dispara milhares de eventos
em poucos minutos). Em modo fila o pico não derruba nada: o webhook enfileira e
os workers vão drenando. Com 2 workers × 5 execuções simultâneas = 10
execuções ao mesmo tempo; um workflow típico de 2 segundos dá ~300 execuções
por minuto.

Olhe o painel do Grafana e siga:

**Adicione worker quando**
- "Jobs aguardando" fica alto por muitos minutos, ou cresce em todo pico e
  demora a voltar a zero;
- a CPU dos workers fica perto de 100% por longos períodos.

Primeiro tente aumentar `N8N_WORKER_CONCURRENCY` (workflows que mais esperam
APIs externas do que usam CPU se beneficiam). Se a CPU já estiver cheia, um
worker a mais na mesma VM de 2 CPUs não ajuda: aumente a VM. Para adicionar um
worker: copie o bloco `n8n-worker-2` como `n8n-worker-3: <<: *n8n-worker` no
`docker-compose.yml`, acrescente o alvo em `config/prometheus/prometheus.yml`
e reserve +640 MB de memória.

**Adicione processo de webhook quando**
- as chamadas externas ficam lentas ou dão timeout, mesmo com a fila vazia;
- a CPU do `n8n-webhook` fica alta ou o atraso do event loop sobe nos picos.

Um processo de webhook só enfileira, então aguenta muito mais que a meta. Para
ter mais de um, é preciso um balanceador na frente (por exemplo várias
réplicas atrás do mesmo serviço no Compose, ou um nginx), e isso normalmente
já pede uma VM maior. Workflows com "Respond to Webhook" no fim seguram a
conexão até o worker terminar: nesses casos o gargalo costuma ser o worker.

**Cresça o Postgres quando** o histórico de execuções fica grande demais:
primeiro reduza `EXECUTIONS_DATA_MAX_AGE` ou salve menos execuções de sucesso.

## Backup

O backup do Postgres é **opcional** e fica no profile `backup`. Sem esse
profile a stack sobe exatamente igual, sem nenhum serviço a mais.

O serviço `backup` (pasta [`backup/`](backup/)):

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

### Como ligar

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

### Enviar para AWS S3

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

### Enviar para Google Cloud Storage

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

### Como restaurar

O comando `restore` (script [`backup/restore.sh`](backup/restore.sh)) recebe o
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
