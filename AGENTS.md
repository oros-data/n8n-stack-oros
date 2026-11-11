# AGENTS.md

Stack n8n em modo fila com Docker Compose: `n8n-main` (UI e agendamentos),
`n8n-webhook`, workers, Postgres, Redis, cloudflared (profile `tunnel`),
Prometheus/Grafana/AlertManager e backup opcional (profile `backup`).
Visão geral no `README.md`, detalhes em `docs/`.

- Validar: `docker compose config --quiet` com um `.env` de teste copiado de
  `.env.example`; teste também com `COMPOSE_PROFILES=tunnel,backup`.
- Nada de segredo no git: o `.env` real nunca é versionado e o
  `.env.example` só tem valores de exemplo.
- NÃO adicione comentários no código nem nas configurações (compose,
  scripts, Dockerfiles, YAML). Explicações vão para `README.md` ou `docs/`.
