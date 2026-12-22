# n8n-stack-oros

Stack n8n em modo fila (queue mode) com Docker Compose, para uma VM pequena
(2 CPUs, 4 GB de RAM). Dimensionada para pelo menos 20 mil execuções e
100 mil eventos de webhook por mês.

## Arquitetura

```
cloudflared ──► n8n-webhook ──► redis (fila) ──► n8n-worker-1 / n8n-worker-2
                                    ▲                       │
n8n-main (UI + agendamentos) ───────┘                       ▼
                     └──────────────────────────────►  postgres
prometheus ──► grafana / alertmanager
```

- `n8n-webhook` é o único caminho de entrada público (só `/webhook/*`, pelo
  túnel Cloudflare); ele enfileira e os workers executam.
- `n8n-main` serve a UI e os agendamentos, só em `127.0.0.1` (acesso por túnel SSH).
- Prometheus, Grafana e AlertManager também ficam só em `127.0.0.1`.
- Todos os processos n8n usam a mesma imagem e a mesma `N8N_ENCRYPTION_KEY`.

## Núcleo compartilhado

O `compose.core.yml` é o núcleo: `redis`, `n8n-main`, `n8n-webhook` e um
modelo `n8n-worker`, com as versões exatas das imagens e só as configurações
que toda stack em modo fila compartilha. O `docker-compose.yml` estende o
núcleo serviço a serviço e acrescenta a política desta stack (Postgres,
retenção, memória, túnel, monitoramento e backup). Outras stacks podem copiar
o núcleo de uma tag `vX.Y.Z`. O contrato está em
[docs/nucleo.md](docs/nucleo.md).

## Início rápido

Pré-requisitos: Docker com Compose, um domínio na Cloudflare e um túnel
criado ([docs/cloudflared.md](docs/cloudflared.md)).

```bash
cp .env.example .env && chmod 600 .env
openssl rand -hex 32      # N8N_ENCRYPTION_KEY (guarde num cofre de senhas)
openssl rand -base64 24   # POSTGRES_PASSWORD e GRAFANA_ADMIN_PASSWORD
openssl rand -hex 24      # REDIS_PASSWORD
# preencha o .env à mão

docker compose config --quiet
docker compose up -d
docker compose ps         # todos devem ficar "healthy"
```

Acesse as interfaces por túnel SSH:

```bash
ssh -L 5678:127.0.0.1:5678 -L 3000:127.0.0.1:3000 \
    -L 9090:127.0.0.1:9090 -L 9093:127.0.0.1:9093 usuario@ip-da-vm
```

n8n em http://localhost:5678, Grafana em http://localhost:3000.
`COMPOSE_PROFILES=` vazio sobe sem túnel (teste local).
`docker compose down -v` **apaga** banco, fila e métricas.

## Documentação

- [Núcleo compartilhado](docs/nucleo.md): o que fica no `compose.core.yml` e
  o que nunca entra nele.
- [Cloudflare Tunnel](docs/cloudflared.md): expor só `/webhook/*`.
- [Backup](docs/backup.md): `pg_dump` agendado opcional (profile `backup`),
  envio para S3/GCS e restauração.
- [Operação](docs/operacao.md): atualização, alertas, memória e dimensionamento.

## Licença

[MIT](LICENSE).
