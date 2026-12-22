# Núcleo compartilhado (`compose.core.yml`)

O `compose.core.yml` guarda a parte do n8n em modo fila que é igual em toda
stack que o usa: esta stack de ensino e outras que o copiam por tag. O
`docker-compose.yml` estende o núcleo serviço a serviço com `extends` e
acrescenta só a política desta stack.

## O que fica no núcleo

Serviços `redis`, `n8n-main`, `n8n-webhook` e `n8n-worker` (um modelo: as
stacks criam `n8n-worker-1`, `n8n-worker-2` e assim por diante estendendo-o).

- Versões exatas das imagens: `n8nio/n8n` e `redis` (8.x, sempre um patch
  exato). O Redis não lê arquivos de dados gravados por uma versão mais nova,
  então baixar a versão do Redis depois de subir exige restaurar um backup.
- Só o que todas as stacks compartilham: modo fila, ligação com o Redis,
  `N8N_ENCRYPTION_KEY`, tipo de banco e variáveis de conexão com valores
  padrão, URL pública (`N8N_HOST`, `N8N_PROTOCOL`, `WEBHOOK_URL`) no main, no
  webhook e nos workers, métricas, health checks, `restart` e logs.

## O que nunca entra no núcleo

- Guardas `${VAR:?}`: elas quebram o `extends` de uma stack que não tem a
  variável. As guardas ficam no arquivo que estende (aqui, o
  `docker-compose.yml`).
- Bind mounts, `container_name` e `name:` no topo: cada stack decide os seus.
- Política de uma stack só. Aqui ficam no `docker-compose.yml`: retenção de
  execuções, modo de dados binários, heap dos runners e do Node, diagnósticos,
  limites de memória, Postgres, cloudflared, monitoramento e backup.

O `docker-compose.yml` estende cada serviço pelo nome original, então o
`n8n-webhook` continua sendo o alvo do túnel.

## Validação

O check `compose-config` roda em cada pull request, num runner hospedado do
GitHub, `docker compose config -q` para o núcleo sozinho e para a stack sem
profile e com `tunnel`, `backup` e `tunnel,backup`, usando `.env.example`.

Uma mudança que não deve reiniciar nada mantém o hash de cada serviço:

```bash
cp .env.example .env
for p in "" tunnel tunnel,backup; do
  COMPOSE_PROFILES=$p docker compose config --hash '*'
done
```

Compare a saída antes e depois da mudança; um serviço com hash diferente
será recriado no próximo `docker compose up -d`.

## Versões

Cada versão publicada do núcleo é uma tag `vX.Y.Z`. Uma regra do repositório
impede mover ou apagar tags `v*`, então quem copia o núcleo por tag recebe
sempre o mesmo arquivo.
