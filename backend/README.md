# Backend: Event Progress Tracker API (MVP: core tracking)

Django 5.2 + DRF. This covers spec modules M1–M9 and M16 (basic) from `../PROJECT_SPEC.md`.

## Run locally (SQLite)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
.\.venv\Scripts\python manage.py migrate
.\.venv\Scripts\python manage.py createsuperuser   # asks for phone + name
.\.venv\Scripts\python manage.py runserver 0.0.0.0:8000
```

- API docs (Swagger): http://localhost:8000/api/docs/
- Admin: http://localhost:8000/admin/
- Android emulator reaches the host at `http://10.0.2.2:8000`

Tests: `.\.venv\Scripts\python manage.py test`

## Run with Docker (PostgreSQL + gunicorn + nginx)

Three containers: `db` (PostgreSQL 16, not reachable from outside), `api` (Django under
gunicorn, runs as a non-root user) and `web` (nginx on port 8000: serves `/static/` and
uploaded photos under `/media/`, passes the rest to the API).

```powershell
cd backend
copy .env.docker.example .env.docker   # then set POSTGRES_PASSWORD (also inside DATABASE_URL),
                                       # DJANGO_SECRET_KEY, DJANGO_ALLOWED_HOSTS, DJANGO_CSRF_TRUSTED_ORIGINS
docker compose up -d --build
docker compose exec api python manage.py createsuperuser
```

- On start, the API container runs migrations and `collectstatic` by itself.
- The app's **Server** setting is `http://<this PC's IP>:8000`, the same as with the dev server.
  Put that IP in `DJANGO_ALLOWED_HOSTS` and in `DJANGO_CSRF_TRUSTED_ORIGINS` (for the admin).
- Another port: `$env:WEB_PORT="8080"; docker compose up -d` (stop `runserver` if it holds 8000).
- `.env.docker` is separate from `.env` so the local dev server keeps using SQLite.

| Task | Command |
|---|---|
| Logs | `docker compose logs -f api` |
| Demo data (test only) | `docker compose exec api python manage.py seed_demo` |
| Tests on PostgreSQL | `docker compose exec api python manage.py test` |
| Update after code changes | `docker compose up -d --build` |
| Back up the database | `docker compose exec -T db pg_dump -U sitelog sitelog > backup.sql` |
| Restore a backup | `Get-Content backup.sql \| docker compose exec -T db psql -U sitelog sitelog` |
| Stop (keeps data) | `docker compose down` |
| Wipe everything, including photos | `docker compose down -v` |

### Deploy to a server by IP (no domain)

Needs Ubuntu or Debian with SSH access and port 80 open in the hosting panel's firewall.

The code comes from git. Secrets (`.env`, `.env.docker`), the local database and photos are
in `.gitignore`, so they never reach the repository; the server makes its own secrets.

Run every server command as root: log in as root, or run `sudo -i` first.

1. **Private repo only:** let the server read it with a read-only deploy key. On the server:
   ```bash
   ssh-keygen -t ed25519 -N "" -f ~/.ssh/sitelog_deploy
   cat ~/.ssh/sitelog_deploy.pub   # add on GitHub: repo → Settings → Deploy keys (leave "write" off)
   printf 'Host github.com\n  IdentityFile ~/.ssh/sitelog_deploy\n' >> ~/.ssh/config
   ```
2. First install, on the server:
   ```bash
   apt-get install -y git
   git clone git@github.com:OWNER/REPO.git /opt/sitelog   # or the https:// URL for a public repo
   cd /opt/sitelog/backend
   bash deploy/server_setup.sh SERVER_IP
   docker compose exec api python manage.py createsuperuser
   ```
   The script installs Docker if needed, writes `.env.docker` with fresh random secrets
   (mode 600, kept on later runs), opens port 80 in ufw if ufw is on, and starts the stack.
3. In the app, set the server to `http://SERVER_IP`. The admin panel is `http://SERVER_IP/admin/`.

If the server already runs a website on port 80, give SiteLog its own port:
`bash deploy/server_setup.sh SERVER_IP 8000`. The app's server is then `http://SERVER_IP:8000`;
open that port in the hosting panel's firewall too. Don't copy `.env.docker.example` by hand:
the script writes `.env.docker` with random secrets and refuses one that still has placeholders.

**Update later:** push from your PC, then on the server:
```bash
cd /opt/sitelog && git pull && cd backend && bash deploy/server_setup.sh SERVER_IP
```
The database, photos and `.env.docker` are kept; migrations run automatically.

Without a domain the traffic is plain HTTP, so passwords and photos cross the internet unencrypted.
Add a domain and HTTPS before real clients use it.

Data lives in the Docker volumes `sitelog_pgdata` (database) and `sitelog_media` (photos).
Health check: `GET /api/health/` (no database or login needed).
For HTTPS, put a TLS proxy (Caddy, Cloudflare Tunnel, a cloud load balancer) in front of
`web` and set `DJANGO_SECURE_COOKIES=true` and `DJANGO_SECURE_SSL_REDIRECT=true`.

## Apps

| App | What it holds |
|---|---|
| `core` | Base model (UUID + timestamps), role constants, tenant header resolution, helpers |
| `accounts` | `User` (login by phone or email), `Tenant` (executioner company), `TenantMembership` |
| `directory` | Central `Person` table, `Organization`, `Team` / `TeamMember` |
| `projects` | `Project`, `ProjectMembership` (role per project), `ProjectContact`, access rules |
| `tracking` | `Item` (master/sub), `ProgressUpdate` + `UpdatePhoto`, `Comment`, `ActivityLog`, business rules |
| `notifications` | In-app `Notification`, FCM `Device` tokens, push sender |

## Key rules (implemented in `tracking/services.py`)

- **Roles per project**: tenant owner/admin → `admin`; otherwise the project membership role
  (`team_leader`, `field_agent`, `client`, `organizer`). Staff roles also need an active
  company membership, so disabling someone in the company cuts all their access at once.
- **Sub-items** nest one level only.
- **Status**: `not_started → in_progress → submitted → completed`.
  - Completion needs a remark and at least one photo.
  - A field agent's completion becomes `submitted`, and a team leader approves or rejects it (a rejection needs a note).
  - A team leader's own completion counts as approved immediately.
  - Only team leaders can reopen a completed item or reset one to `not_started`.
  - A new status change supersedes a pending submission.
- **Progress**:
  - A leaf counts 100% only when `completed`.
  - A master with active sub-items takes the weighted average of them (default weight 1), and its status is derived from them.
  - Project progress is the weighted average of active master items.
  - Two figures are kept: `reported_progress` (counts submitted items) and `approved_progress`.
- **No hard deletes**: items are disabled with a required reason, which removes them from progress but keeps them on record.
- **Visibility**:
  - Updates and comments are `shared` or `internal`. Clients and organizers only ever see `shared` content.
  - `cost` and `budget` are hidden from them, and cost edits are logged internally.
  - Client comments are always shared.
- **Timeline**: every change writes one `ActivityLog` row, and all timelines read from it.
- **Offline-safe**: items, updates and comments accept a client-generated `id`. Re-sending the same id returns the existing record (200) instead of duplicating it.

## Main endpoints

| Method & path | Purpose |
|---|---|
| `POST /api/auth/register/`, `POST /api/auth/token/` (`phone` = phone or email), `POST /api/auth/token/refresh/`, `GET/PATCH /api/auth/me/` | Auth |
| `GET/POST /api/tenants/` | Companies you belong to; creating one makes you owner |
| `/api/memberships/` (+ `/{id}/disable/`, `/{id}/enable/`) | Company staff. Send `X-Tenant-ID` if you have several companies |
| `/api/people/`, `/api/organizations/`, `/api/teams/` (+ `deactivate`/`activate`, team `members`) | Directory |
| `/api/projects/` | Project list and CRUD |
| `/api/projects/{id}/members/`, `members/{mid}/disable/` | Project access |
| `/api/projects/{id}/contacts/` | Contact card |
| `/api/projects/{id}/dashboard/` | Project summary |
| `/api/projects/{id}/timeline/` | Project activity |
| `/api/items/?project=` (filters: `parent=none`, `work_status`, `flag`, `updated_since`, `search`) | Items |
| `POST /api/items/{id}/deactivate/` `{reason}`, `/activate/`, `/flag/` `{flag, note}`, `GET /timeline/` | Item actions |
| `POST /api/updates/` (multipart: `item`, `remark`, `status_to`, `visibility`, `captured_at`, `photos`×n, `photos_in_app`×n) | Post a progress update |
| `GET /api/updates/?project=&approval_state=pending` | Approval queue |
| `POST /api/updates/{id}/approve/`, `/reject/` `{note}` | Review |
| `/api/comments/?item=` or `?update=` or `?project=` | Comments |
| `/api/notifications/` (+ `read`, `read-all`, `unread-count`), `/api/devices/` | Notifications |

## Not in this MVP (per spec phases)
Logistics status, issues and announcements, reminders, gallery, templates and Excel import,
manpower, finance, reports. File storage is local disk. Switch to S3/R2 via
`django-storages` before production.
