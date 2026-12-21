# SmartShelfKart on Oracle Cloud Always Free ARM

This package runs the Nova FastAPI backend (`rag_backend`) on an **Always Free
Ampere A1** VM: Ubuntu 22.04 or 24.04, `aarch64`, **2 OCPU / 12 GB RAM**,
**$0/month** while you stay inside Always Free limits.

Caddy sits in front, terminates HTTPS when a domain is set, and streams
`/api/chat/stream` without buffering. The Flutter app keeps talking to Cloud
Run until you rebuild it with a new `AI_BACKEND_URL`.

Nothing in this directory is a secret. Real keys live only on the VM.

## What stays free

| Piece | Choice | Why it stays $0 |
|---|---|---|
| Compute | Always Free `VM.Standard.A1.Flex`, 2 OCPU, 12 GB | Ampere A1 Always Free allowance |
| OS | Ubuntu 22.04 / 24.04 Minimal aarch64 | No license fee |
| TLS | Caddy + Let's Encrypt | Free certificates |
| Model | `GEMINI_API_KEY` from Google AI Studio | Free-tier Gemini API, not Vertex AI |
| CI deploy | Manual GitHub Action | Does not run on pull requests |

Do **not** attach a paid load balancer, extra boot volume beyond the free
allowance, or a public IPv4 reservation you are billed for. Stay in your home
region. Idle Always Free VMs can be reclaimed; a `/health` check after a few
days of quiet is worth doing.

## a) Create the VM (Mumbai or Hyderabad)

1. Sign in to [Oracle Cloud](https://cloud.oracle.com/) and open
   **Compute → Instances → Create instance**.
2. Name: `smartshelfkart-nova`.
3. Image: **Canonical Ubuntu 22.04** or **24.04** (aarch64).
4. Shape: **Ampere → VM.Standard.A1.Flex**.
   - OCPU: **2**
   - Memory: **12 GB**
5. Networking: assign a **public IPv4** address. Use the default VCN or create
   one with a public subnet.
6. SSH keys: paste your public key. You will log in as `ubuntu`.
7. Boot volume: leave the default (Always Free includes 200 GB total block
   storage).
8. Create the instance. Prefer **India West (Mumbai)** `ap-mumbai-1` or
   **India South (Hyderabad)** `ap-hyderabad-1` if those are your home region.
   Always Free A1 capacity is often tight; if create fails with "out of
   capacity", retry later or try the other Indian region **only if it is your
   home region**.

### Open Security List ports 80 and 443

The VCN firewall is separate from the VM firewall. Both must allow traffic.

1. Open the instance → subnet → **Security List**.
2. Add **ingress** rules:

   | Source | Protocol | Dest. port | Purpose |
   |---|---|---|---|
   | `0.0.0.0/0` | TCP | 22 | SSH (skip if already present) |
   | `0.0.0.0/0` | TCP | 80 | HTTP + Let's Encrypt HTTP-01 |
   | `0.0.0.0/0` | TCP | 443 | HTTPS |

3. Save. Leave egress at the default allow-all so the VM can reach Gemini,
   Firebase, Docker Hub, and Let's Encrypt.

Optional DNS: create an **A record** for your API host (for example
`nova.smartshelfkart.com`) pointing at the VM public IP. You can boot on HTTP
first and add DNS later.

## b) Run `bootstrap-vm.sh`

From your laptop:

```bash
ssh ubuntu@<VM_PUBLIC_IP>
```

On the VM:

```bash
sudo apt-get update -y
sudo apt-get install -y git
git clone https://github.com/himanshudixit2002/stock_management.git
cd stock_management
sudo bash deploy/oracle-free/bootstrap-vm.sh
```

The script is idempotent. It:

- installs Docker Engine and the Compose plugin
- opens ports 80/443 in **ufw and iptables** (Oracle Ubuntu images reject
  those ports in iptables even after ufw allows them)
- copies or updates the repo at `/opt/smartshelfkart`
- starts `rag_backend` + Caddy **only after** `.env` and the Firebase JSON
  are in place

If this is the first run, it will stop after writing a placeholder `.env` and
print the two files you still need to drop in. That is expected.

Log out and back in after the first run so your `ubuntu` user picks up the
`docker` group, or keep using `sudo docker`.

## c) Drop in `.env` and the Firebase service account

On the VM:

```bash
sudo nano /opt/smartshelfkart/deploy/oracle-free/.env
```

Set at least:

```bash
GEMINI_API_KEY=AIza...          # Google AI Studio free-tier key
FIREBASE_PROJECT_ID=stockmanagement-27af8
NOVA_DOMAIN=                    # empty until DNS is ready
```

Copy the Firebase Admin SDK JSON (Firebase console → Project settings →
Service accounts → Generate new private key):

```bash
sudo mkdir -p /opt/smartshelfkart/deploy/oracle-free/secrets
sudo cp ~/firebase-adminsdk.json \
  /opt/smartshelfkart/deploy/oracle-free/secrets/firebase-service-account.json
sudo chmod 600 /opt/smartshelfkart/deploy/oracle-free/.env \
  /opt/smartshelfkart/deploy/oracle-free/secrets/firebase-service-account.json
```

Start (or re-run bootstrap):

```bash
sudo bash /opt/smartshelfkart/deploy/oracle-free/bootstrap-vm.sh
```

When DNS is live, set `NOVA_DOMAIN=nova.example.com` in `.env` and restart
Caddy so it can request the certificate:

```bash
cd /opt/smartshelfkart/deploy/oracle-free
sudo docker compose up -d
```

Reporting (Spring Boot + PostgreSQL 16) is optional and off by default:

```bash
# set a real POSTGRES_PASSWORD in .env first
sudo docker compose --profile reporting up -d --build
```

## d) Verify `/health` and `/api/chat/stream`

Health is unauthenticated:

```bash
# HTTP while NOVA_DOMAIN is empty
curl -fsS http://<VM_PUBLIC_IP>/health

# HTTPS after the domain is set
curl -fsS https://nova.example.com/health
```

Expect JSON with `"status":"ok"`. `"provider"` should mention Gemini once a
real `GEMINI_API_KEY` is loaded (`lazy` is normal until the first model call).

Streaming needs a signed-in Firebase ID token and a workspace id. From a
machine that already has those values:

```bash
curl -N -X POST "https://nova.example.com/api/chat/stream" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <FIREBASE_ID_TOKEN>" \
  -H "x-company-id: <COMPANY_ID>" \
  -d '{"question":"what is running low?","company_id":"<COMPANY_ID>"}'
```

`-N` disables curl buffering. You should see `data: {...}` frames arrive over
time, not as one blob at the end. If frames stall until the answer is
complete, Caddy is buffering — confirm `flush_interval -1` is still in the
`Caddyfile` and recreate the container.

On the VM:

```bash
cd /opt/smartshelfkart/deploy/oracle-free
sudo docker compose ps
sudo docker compose logs -f rag_backend caddy
```

## e) Point the Flutter app at this backend

`lib/services/ai_backend.dart` reads a compile-time override and otherwise
keeps the existing Cloud Run default:

```dart
String.fromEnvironment(
  'AI_BACKEND_URL',
  defaultValue: 'https://rag-backend-647731796550.asia-south1.run.app',
)
```

Rebuild with the VM URL (no trailing slash):

```bash
# Domain + HTTPS
flutter build apk --dart-define=AI_BACKEND_URL=https://nova.example.com
flutter build appbundle --dart-define=AI_BACKEND_URL=https://nova.example.com
flutter build web --dart-define=AI_BACKEND_URL=https://nova.example.com
flutter build ios --dart-define=AI_BACKEND_URL=https://nova.example.com

# Temporary HTTP on the public IP (debug only)
flutter run --dart-define=AI_BACKEND_URL=http://<VM_PUBLIC_IP>
```

Release mobile builds should use HTTPS. Cleartext HTTP is blocked on modern
Android/iOS unless you add a debug exception.

Flutter web also needs the page origin to be on the backend CORS allowlist
(`https://smartshelfkart.com`, Firebase Hosting, localhost). Native apps are
unaffected.

## Manual GitHub deploy

After the VM is bootstrapped, add repository secrets:

- `ORACLE_HOST` — public IP or `nova.example.com`
- `ORACLE_USER` — `ubuntu`
- `ORACLE_SSH_KEY` — private key matching the VM

Then run **Actions → Deploy Oracle Always Free → Run workflow**. The job
SSHs in, fast-forwards `main`, rebuilds `rag_backend`, and checks `/health`.
It never runs on pull requests.

## Files

| File | Role |
|---|---|
| `docker-compose.yml` | `rag_backend`, Caddy, optional `reporting` profile |
| `Caddyfile` | HTTPS/HTTP reverse proxy, SSE, `/health`, security headers |
| `.env.example` | Documented variables, no real secrets |
| `bootstrap-vm.sh` | One-command Ubuntu ARM setup |
| `.github/workflows/deploy-oracle.yml` | Manual SSH deploy |

## Troubleshooting

**`curl: (7) Failed to connect`** — Security List is missing 80/443, or
iptables still has Oracle's REJECT rule. Re-run `bootstrap-vm.sh`.

**Caddy cannot obtain a certificate** — `NOVA_DOMAIN` must match DNS, port 80
must be reachable from the internet, and nothing else may bind 80/443.

**`/health` is ok but chat returns 401** — the Firebase JSON is missing or
belongs to a different project than the app.

**Chat answers without Gemini / tries Vertex** — `GEMINI_API_KEY` is empty or
still the placeholder. Set a real AI Studio key and
`docker compose up -d --build rag_backend`.

**Out of capacity when creating A1** — Always Free ARM is scarce. Retry, or
create 1 OCPU first and resize later, still within 2 OCPU / 12 GB if you want
this guide's sizing.
