# AGENTS.md

Stack n8n em modo fila com Docker Compose: `n8n-main` (UI e agendamentos),
`n8n-webhook`, workers, Postgres, Redis, cloudflared (profile `tunnel`),
Prometheus/Grafana/AlertManager e backup opcional (profile `backup`).
Visão geral no `README.md`, detalhes em `docs/`.

- `compose.core.yml` é o núcleo compartilhado (`redis`, `n8n-main`,
  `n8n-webhook`, modelo `n8n-worker`); o `docker-compose.yml` o estende
  serviço a serviço. No núcleo só entra o que toda stack compartilha, com
  versões exatas de imagem; nada de guardas `${VAR:?}`, bind mounts,
  `container_name` ou `name:` no topo. Política desta stack fica no
  `docker-compose.yml`. Contrato em `docs/nucleo.md`.

- Validar: `docker compose config --quiet` com um `.env` de teste copiado de
  `.env.example`; teste também com `COMPOSE_PROFILES=tunnel,backup` e o
  núcleo sozinho (`docker compose -f compose.core.yml config --quiet`). Uma
  mudança que não deve reiniciar contêineres mantém
  `docker compose config --hash '*'` igual em cada profile.
- Nada de segredo no git: o `.env` real nunca é versionado e o
  `.env.example` só tem valores de exemplo.
- NÃO adicione comentários no código nem nas configurações (compose,
  scripts, Dockerfiles, YAML). Explicações vão para `README.md` ou `docs/`.
