# Operação

## Atualizar o n8n

Troque a versão da imagem `n8nio/n8n` no `compose.core.yml` (vale para todos
os processos n8n de uma vez), leia as notas de versão e rode
`docker compose up -d`. A imagem do Redis também fica no núcleo; veja
[docs/nucleo.md](nucleo.md) antes de mudá-la.
Todas as imagens têm versão fixa; ao atualizar o Postgres, atualize também
`backup/Dockerfile`.

## Monitoramento e alertas

Todos os processos n8n expõem `/metrics`; as métricas de fila
(`n8n_scaling_mode_queue_jobs_*`) saem do `n8n-main`. Alertas em
`config/prometheus/alerts.yml`:

| Alerta | Quando dispara |
|---|---|
| `N8nWorkerFora` | Um worker sem responder por 2 minutos. |
| `N8nProcessoFora` | `n8n-main` ou `n8n-webhook` sem responder por 2 minutos. |
| `N8nFilaParada` | Há jobs aguardando e nenhum foi concluído ou falhou em 10 minutos. |

O receptor `padrao` do AlertManager não envia nada para fora: os alertas
aparecem na UI dele. Para notificações, acrescente uma integração em
`config/alertmanager/alertmanager.yml`, sem colocar senhas ou tokens no
repositório.

## Memória (VM de 4 GB)

Cada serviço tem `mem_limit`, e cada processo n8n tem o heap do Node limitado
abaixo do limite do contêiner, para que um workflow pesado falhe com erro de
memória antes de o kernel matar o contêiner.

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
| backup (opcional) | 128 MB |

A soma é ~3,3 GB (~3,4 GB com backup); em repouso a stack usa ~1,4 GB.
Evite rodar outras coisas na VM.

## Como dimensionar

A meta (20 mil execuções e 100 mil webhooks por mês) dá em média menos de 3
eventos por minuto; o que importa são os picos. Em modo fila o webhook só
enfileira e os workers drenam: 2 workers × 5 execuções simultâneas.

- **Mais worker** quando "Jobs aguardando" fica alto por muitos minutos.
  Primeiro aumente `N8N_WORKER_CONCURRENCY`; se a CPU já estiver cheia, aumente
  a VM. Para um worker novo, copie `n8n-worker-2` como
  `n8n-worker-3: <<: *n8n-worker`, acrescente o alvo em
  `config/prometheus/prometheus.yml` e reserve +640 MB.
- **Mais processo de webhook** só quando as chamadas ficam lentas com a fila
  vazia. Exige um balanceador na frente e normalmente uma VM maior.
- **Postgres grande demais**: reduza `EXECUTIONS_DATA_MAX_AGE` ou salve menos
  execuções de sucesso.
