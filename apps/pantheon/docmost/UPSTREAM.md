# Docmost — Upstream-Abgleich (Rezept Teil 0)

Ermittelt am 21.12.2026 durch Claude Code. Grundlage für die Platzhalter in `docs/rezepte/rezept-docmost-pantheon.md`.

## Quellen

| Quelle | Stand |
|---|---|
| `github.com/docmost/docmost` | Tag `v0.98.2`, Commit `68afe36fde8e9530356df4b031701f9f57abc4e6` (19.12.2026) |
| `docker.io/docmost/docmost` | `0.98.2` = `latest`, Index-Digest `sha256:a1cb9a3350daeed0929217df75801962f60ad6552f471f03184eb1e5e5a438e5`; `v0.98.2` existiert nicht (404) |

## Versionen

| Komponente | Image | Tag | Herkunft |
|---|---|---|---|
| Docmost | `docker.io/docmost/docmost` | `0.98.2` | neuestes Release; Tags im Docker Hub ohne `v` |
| Redis | `docker.io/library/redis` | `8.12-alpine` | wie AFFiNE |
| rclone | `docker.io/rclone/rclone` | `1.76.0` | wie OpenCloud-Sidecar |

## Release-Notes 0.98.0–0.98.2

- **0.98.0 (Bruch):** Image auf Docker Hardened Images, keine Shell, kein `curl`/`wget`/`pnpm`; Startbefehl `node dist/main`. Health-Checks nur per HTTP.
- **0.98.1:** Linkvorschauen — der Server ruft eingefügte URLs selbst ab; abschaltbar mit `DISABLE_LINK_PREVIEWS` (in Pantheon `true`).
- **0.98.2:** nur Node 26.15.1 und Sicherheitsupdates.

## Image

| Eigenschaft | Wert |
|---|---|
| Benutzer | `1000` (numerisch) |
| Port | `3000/tcp` |
| Volume | `/app/data/storage` |
| WorkingDir / Cmd | `/app/apps/server` / `node dist/main` |
| Env im Image | `NODE_ENV=production`, `NODE_OPTIONS=--no-webstorage` |

Das veröffentlichte Image entspricht `Dockerfile.hardened` (`dhi.io/node:26-debian13`, `USER 1000`). Das `Dockerfile` im Repository (`node:26-slim`, `USER node`, mit `curl`/`bash`) ist **nicht** das offizielle Image.

## Datenbank

- Migrationen laufen beim Start: `DatabaseModule.onApplicationBootstrap` → `migrateToLatest()`, wenn `NODE_ENV=production` (im Image gesetzt); erst danach `listen`.
- Extensions aus den Migrationen: `unaccent`, `pg_trgm` (`20250729T213756`). Kein `vector`. In Pantheon über die `Database`-CR angelegt.

## Health

| Pfad | Prüft | Verwendung |
|---|---|---|
| `/api/health` | Ping Postgres und Redis | Readiness, Startup |
| `/api/health/live` | nichts (liefert `ok`) | Liveness |

## Umgebungsvariablen (Voreinstellungen aus `environment.service.ts`)

| Variable | Voreinstellung | Pantheon |
|---|---|---|
| `FILE_UPLOAD_SIZE_LIMIT` | `50mb` | `50mb` |
| `SMTP_SECURE` / `SMTP_IGNORETLS` | `false` / `false` | `false` / nicht gesetzt (Port 587, STARTTLS) |
| `SEARCH_DRIVER` | `database` | nicht gesetzt |
| `DISABLE_TELEMETRY` | `false` | `true` |
| `DISABLE_LINK_PREVIEWS` | `false` | `true` |
| `DRAWIO_URL` | leer (→ `embed.diagrams.net` im Browser) | nicht gesetzt |
| `IFRAME_EMBED_ALLOWED` | `false` | nicht gesetzt (betrifft nur das Einbetten von Docmost in fremde Seiten) |

## Registrierung und Setup

- Kein öffentlicher Signup-Endpunkt in der Community Edition; `authService.register` wird nur aus `ee` aufgerufen. Konten entstehen per Einladung.
- `SetupGuard`: Sobald ein Workspace existiert, antwortet `POST /api/auth/setup` mit 403 „Workspace setup already completed.“
- `emailDomains` (erlaubte Domains) wird im Community-Code nur beim Annehmen einer Einladung geprüft → im Workspace leer lassen.

## AFFiNE

Entfällt: Greenfield (Rezept, Entscheidung 11). Bestand am 21.12.2026: DB `affine` 22 MB, Blobs 1,9 MB (nur für das Schlussarchiv H.1).
