# Cloudflare Tunnel: só `/webhook/*` público

O `cloudflared` abre um túnel de **saída** da VM até a Cloudflare. Nenhuma
porta precisa ficar aberta no firewall da VM, e só o que estiver nas regras do
túnel chega ao n8n.

## 1. Criar o túnel

1. No painel da Cloudflare: **Zero Trust → Networks → Tunnels → Create a tunnel**
   (tipo *Cloudflared*).
2. Dê um nome (ex.: `n8n-vm`) e copie o **token** mostrado no comando de
   instalação (a parte depois de `--token`).
3. Cole o token em `CLOUDFLARE_TUNNEL_TOKEN` no `.env` da VM. Ele é um segredo:
   nunca coloque no repositório.

## 2. Regras de rota (Public Hostnames)

Na aba **Public Hostname** do túnel, crie **uma** rota:

| Campo | Valor |
|---|---|
| Subdomain / Domain | o mesmo de `N8N_HOST` (ex.: `n8n.nossodominio.com`) |
| Path | `^/webhook/.*` |
| Service | `HTTP` → `n8n-webhook:5678` |

Não crie rota para o `n8n-main`. Qualquer outro caminho do hostname cai na
regra final do túnel (`http_status:404`).

Mesmo que alguém crie uma rota errada, o destino é o `n8n-webhook`, que não
serve o editor do n8n: a UI continua acessível só por túnel SSH.

> Se você também usa formulários do n8n (`/form/*`) ou workflows com "Wait"
> retomados por URL (`/webhook-waiting/*`), acrescente rotas para esses
> caminhos apontando para o mesmo `n8n-webhook:5678`.

## 3. Subir

Com `COMPOSE_PROFILES=tunnel` no `.env`:

```bash
docker compose up -d
docker compose logs -f cloudflared   # espere "Registered tunnel connection"
```

Teste: `curl -i https://n8n.nossodominio.com/webhook/<caminho>` deve chegar ao
workflow ativo, e `https://n8n.nossodominio.com/` deve dar 404.

O `cloudflared` não tem health check no Compose: a imagem oficial não traz
`wget`/`curl`. Acompanhe o status do túnel no painel da Cloudflare.
