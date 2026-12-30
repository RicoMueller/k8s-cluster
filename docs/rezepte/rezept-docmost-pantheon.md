# Kochrezept: Docmost auf Pantheon (Wiki, löst AFFiNE ab)

> Docmost als gemeinsames Wiki für Rico und den Geschäftspartner auf dem Pantheon-Cluster: Datenbank im Shared-Cluster `pantheon-pg`, Anhänge auf einem `qnap-iscsi`-PVC mit QNAP-Snapshots und nächtlichem Off-site-Backup (rclone crypt als Sidecar, Muster OpenCloud H.3), Systemmails über `noreply@rm-it.org`, Cloudflare Access vor dem Login, Updates über Renovate-Pull-Requests. **Docmost ersetzt AFFiNE vollständig** — Dokumente und Whiteboards ziehen um, danach wird AFFiNE hinter einem Entscheidungstor abgebaut (Block H).

*Rezeptversion: 1.0 — Dezember 2026 · Cluster: Pantheon · Zielversion: Docmost `__DOCMOST_TAG__` (Recherche 17.12.2026: neuestes Release `v0.98.1` vom 02.12.2026, in 0.1 bestätigen)*

> **Status:** Entwurf vom 17.12.2026; begonnen am 21.12.2026 mit Teil 0 (vor Abschluss von OpenCloud Block I, siehe Changelog 1.1). Die Fakten zu Docmost stammen aus der offiziellen Dokumentation (Installation, Umgebungsvariablen, Konfiguration, Import) und den Release-Notes; alles, was dort nicht eindeutig steht, prüft **Teil 0** gegen Image und Quellcode, bevor eine Datei entsteht. Werte, die erst Teil 0 ermittelt, stehen als `__NAME__` im Rezept.

> **Reihenfolge der Vorhaben (CLAUDE.md: sequenziell).** Start frühestens, wenn OpenCloud Block I abgeschlossen ist. OpenCloud Block J wartet danach ohnehin ≥ 30 Tage auf Alltagserfahrung; ob Docmost in diese Wartezeit fällt, entscheidet Rico beim Start. Beim Start `CLAUDE.md` → „Laufendes Vorhaben" auf dieses Rezept umstellen (0.0).

---

## Inhalt

- **Zweck** · **Entscheidungen** · **Blockplan** · **Voraussetzungen** · **Hintergrund**
- **Architekturentscheidungen 1–6**
- **Repository-Struktur**
- **Teil 0** — Vorab-Checks, Versionen, AFFiNE-Bestandsaufnahme *(Claude Code)*
- **Block A** — Secrets *(Rico)*
- **Block B** — Datenbank *(Claude Code)*
- **Block C** — App-Manifeste, Off-site-Sidecar, Renovate *(Claude Code)*
- **Block D** — Rollout und interne Verifikation *(Claude Code)*
- **Block E** — Externer Zugang, Workspace, Partner *(⏸ HALT, Rico)*
- **Block F** — Backup: Snapshots, Off-site-Erstlauf, Restore-Probe *(1 HALT)*
- **Block G** — Greenfield-Start und Live-Test *(Rico und Partner, Claude Code prüft)*
- **Block H** — Entscheidungstor und Abbau von AFFiNE *(Rico entscheidet)*
- **Definition of Done** · **Stolpersteine** · **Bewusst zurückgestellt** · **Changelog**

---

## Zweck

Ein Wiki für zwei Personen, das AFFiNE ablöst. Ergebnis dieses Rezepts:

1. Docmost läuft unter `https://wiki.rm-it.org`, abgesichert durch Cloudflare Access (E-Mail-OTP) **vor** dem Docmost-Login.
2. Ein Workspace mit Rico als Eigentümer und dem Partner als Mitglied; offene Registrierung ist aus.
3. Die Datenbank `docmost` liegt in `pantheon-pg` und ist damit im WAL-Archiving und den Barman-Backups nach Hetzner.
4. Anhänge liegen auf einem PVC (10 Gi, erweiterbar), gesichert durch QNAP-Snapshots (täglich, 14 Tage) und ein nächtliches, verschlüsseltes Off-site-Backup auf die Hetzner Storage Box — **ab dem ersten Tag**.
5. Docmost verschickt Systemmails (Einladungen, Passwort-Reset) als `Pantheon Wiki <noreply@rm-it.org>` über IONOS.
6. Image-Updates kommen als Renovate-Pull-Request mit eigener Regel — **ab dem ersten Tag**.
7. Docmost startet leer (Greenfield, Entscheidung 11); AFFiNE ist abgebaut (Block H), Datenbank und Blobs sind vorher endgültig archiviert.

## Entscheidungen (Rico, 17.12.2026)

| # | Frage | Entscheidung |
|---|---|---|
| 1 | Eigenes Wiki oder AFFiNE-Dokumentmodus? | **Docmost ersetzt AFFiNE vollständig** (Dokumente und Whiteboards) |
| 2 | Lizenz und Anmeldung | Docmost Community Edition (AGPL-3.0), lokale Konten, kein SSO |
| 3 | Zeitpunkt | Nach OpenCloud Block I |
| 4 | Hostname | `wiki.rm-it.org` |
| 5 | Zugangsschutz | Cloudflare Access (E-Mail-OTP) vor dem Login; Access-Application **vor** dem DNS-Eintrag, zuerst nur Ricos Adresse |
| 6 | Anhänge | PVC `qnap-iscsi`, 10 Gi (`allowVolumeExpansion: true` ist gesetzt) |
| 7 | Backup | Datenbank über Barman; Anhänge über QNAP-Snapshots **und Off-site-Sidecar direkt mit der Implementierung**; Restore-Probe |
| 8 | Systemmails | IONOS-Postfach `noreply@rm-it.org` wiederverwenden |
| 9 | Erstes Konto | Rico legt den Workspace an, Partner per Einladung, Registrierung bleibt zu |
| 10 | Renovate | **Eigene Regel direkt mit der Implementierung** |
| 11 | Umzug aus AFFiNE? *(Rico, 21.12.2026)* | **Nein — Greenfield.** Docmost startet leer; kein Export aus AFFiNE, keine Übernahmeliste. AFFiNE wird vor dem Abbau nur technisch archiviert (H.1) |
| — | Später | Struktur der Spaces, Homepage-Kachel (kommt mit dem Abbau von AFFiNE in Block H ohnehin) |

## Blockplan

| Block | Inhalt | Rico aktiv | Claude Code | HALTs | Wirkung im Cluster |
|---|---|---|---|---|---|
| 0 ✅ 21.12.2026 | Rezept einchecken, Vorab-Checks, Versionen, Image-Eigenschaften, AFFiNE-Bestand | ~5 Min | ~25 Min | 0 | keine |
| A ✅ 21.12.2026 | Secrets: Datenbank, App, SMTP, Off-site (Storage-Box-Sub-Account) | ~20 Min | Prüfung `ENC[` | — | keine |
| B ✅ 21.12.2026 | DatabaseRole und Database | Push freigeben | ~10 Min | 0 | Rolle + Datenbank live |
| C ✅ 21.12.2026 | Namespace, PVC, Redis, Deployment mit Sidecar `offsite`, Service, Route, Renovate-Regel | Push freigeben | ~30 Min | 0 | keine (noch kein Schalter) |
| D ✅ 21.12.2026 | Flux-Kustomization `apps-docmost`, Rollout, `/api/health` | Push freigeben | ~15 Min | 0 | Docmost läuft intern |
| E ✅ 21.12.2026 | Access-Application, DNS, Workspace-Setup **ohne Pause**, Partner, Mailtest | ~20 Min | Gegenproben | 1 | extern erreichbar |
| F ✅ 22.12.2026 | QNAP-Snapshots, Off-site-Erstlauf, Restore-Probe | ~5 Min | ~15 Min | 1 | Backup aktiv |
| G ✅ 21.12.2026 | Greenfield: Spaces anlegen, Live-Test zu zweit (Umzug entfällt, Entscheidung 11) | ~30 Min (zu zweit) | Prüfungen | 0 | — |
| H | Entscheidungstor, Schlussarchiv, AFFiNE abbauen | ~20 Min | ~20 Min | 2 | AFFiNE entfernt |

**Nachmittag-Ziel:** Teil 0 bis F in einem Durchgang (≈ 3 h, davon Rico ≈ 1 h). Block G ist Inhaltsarbeit und hängt am Umfang in AFFiNE; Block H frühestens 14 Tage später.

## Voraussetzungen

| Voraussetzung | Herkunft |
|---|---|
| Flux CD, SOPS/age, eine Flux-Kustomization je App | Repo-Konvention |
| StorageClass `qnap-iscsi` (`reclaimPolicy: Delete`, `allowVolumeExpansion: true`) | `infrastructure/controllers/storage/qnap-iscsi/storageclass.yaml` |
| `pantheon-pg` (PG 18, CNPG 1.30), Barman aktiv | `rezept-cnpg-backup-pantheon.md` |
| `pantheon-gateway` mit HTTP-Listener (Tunnel) und HTTPS-Listener (`*.rm-it.org`, LAN) | OpenCloud Block B |
| Tunnel `pantheon-apps`, One-time PIN als IdP in Cloudflare Access | Paperless Teil A |
| Postfach `noreply@rm-it.org`, SPF/DKIM/DMARC in der Cloudflare-Zone | AFFiNE Teil G |
| Hetzner Storage Box `u620152` mit freiem Sub-Account-Platz (belegt: `sub1` Paperless, `sub2` UrdaSot-Archiv, `sub3` OpenCloud) | OpenCloud 0.6 / H.2 |
| Lokal: `kubectl-cnpg`, `cloudflared`, `openssl`, `rclone`, `sops` | — |

**Offizielle Dokumentation:**
- [Docmost — Installation](https://docmost.com/docs/installation)
- [Docmost — Environment Variables](https://docmost.com/docs/self-hosting/environment-variables)
- [Docmost — Configuration](https://docmost.com/docs/self-hosting/configuration)
- [Docmost — Import/Export](https://docmost.com/docs/user-guide/import-export)
- [Docmost — Editions (Community vs. Enterprise)](https://docmost.com/docs/editions)
- [Docmost — Releases](https://github.com/docmost/docmost/releases)

---

## Hintergrund — was Docmost braucht

| Komponente | Rolle in Pantheon |
|---|---|
| `docker.io/docmost/docmost` | Server und Web-Client in einem Image, Port 3000, `CMD ["node", "dist/main"]`. **Seit 0.98.0 auf Docker Hardened Images: keine Shell, kein `curl`/`wget`** — `kubectl exec … sh` geht nicht, Health-Checks nur per HTTP-Probe. |
| PostgreSQL | Datenbank `docmost`; Extensions `unaccent` und `pg_trgm` (Migrationen, Teil 0.4), kein pgvector (nur KI-Funktionen, die aus bleiben). Volltextsuche über PostgreSQL (`SEARCH_DRIVER=database`, Voreinstellung, wird nicht gesetzt). |
| Redis | Warteschlangen (Mail, Import) und Echtzeit-Zusammenarbeit. Upstream-Compose: `--appendonly yes --maxmemory-policy noeviction`. |
| SMTP | `smtp.ionos.de:587` (STARTTLS), Absender `noreply@rm-it.org` |

| Pfad im Container | Inhalt | Storage in Pantheon |
|---|---|---|
| `/app/data/storage` | Anhänge, Bilder, Avatare, Diagramm-Dateien (Excalidraw, draw.io) | PVC `docmost-storage` (`qnap-iscsi`, 10 Gi) |
| — | Seiten, Spaces, Konten, Kommentare, Seitenhistorie | Datenbank `docmost` in `pantheon-pg` |

> **Merksatz für das Backup:** Seiteninhalte stecken in der Datenbank (Barman, Hetzner Object Storage). Anhänge und Zeichnungen liegen auf dem PVC (QNAP-Snapshots + Off-site-Sidecar). Eine Wiederherstellung braucht **beides**, am besten vom selben Tag.

---

## Architekturentscheidung 1: Datenbank im Shared-Cluster `pantheon-pg`

> **Entscheidung:** Datenbank `docmost` und Rolle `docmost` deklarativ über CNPG-CRDs in `infrastructure/controllers/databases/pantheon-pg/`, wie AFFiNE und Keycloak. Keine Extension in der `Database`-CR, solange Teil 0.4 keine fordert. **Nachtrag 21.12.2026:** Teil 0.4 fordert `unaccent` und `pg_trgm` → beide in der `Database`-CR (B.1).
>
> **Verworfen:** eigener PostgreSQL-Pod wie im Upstream-Compose (`postgres:18`) — ungesichert, eigener Lebenszyklus, widerspricht der Pantheon-Datenbankstrategie.

## Architekturentscheidung 2: Konfiguration nur über Umgebungsvariablen, Geheimnisse aus SOPS

> Docmost liest seine gesamte Konfiguration aus Umgebungsvariablen. `APP_SECRET` (≥ 32 Zeichen; mit dem Standardwert startet Docmost nicht), das Datenbank-Passwort und das SMTP-Passwort kommen aus SOPS-Secrets; alles andere steht im Klartext im Deployment.
>
> - **`DATABASE_URL` wird per `$(DOCMOST_DB_PASSWORD)` zusammengesetzt** — die Variable muss **vor** `DATABASE_URL` stehen (AFFiNE-Stolperstein 3). Passwort nur hex (AFFiNE-Stolperstein 1: `/`, `+`, `=` zerbrechen die URL).
> - **`enableServiceLinks: false`** (Paperless-Lehre): Ein Service `docmost` würde sonst `DOCMOST_PORT=tcp://…` injizieren.
> - **`DISABLE_TELEMETRY=true`**: Docmost sendet sonst Versions- und Mengenzahlen an den Hersteller.

## Architekturentscheidung 3: Zugang — Access vor dem Login, Registrierung zu, keine nativen Apps

> **Problemstellung.** Nach dem ersten Start zeigt Docmost eine Setup-Seite; **wer sie zuerst aufruft, wird Workspace-Eigentümer** (Doku: „you will become the workspace owner"). Das ist dasselbe Erster-Besucher-Risiko wie bei AFFiNE `/admin`.
>
> **Entscheidung:**
> 1. **Cloudflare Access (E-Mail-OTP) vor Docmost**, Access-Application **vor** dem DNS-Eintrag (Paperless-Lehre 1.20, AFFiNE ADR 4). Policy zuerst nur Ricos Adresse; Setup sofort nach dem DNS-Eintrag (E.3), dann erst der Partner.
> 2. **Partner per Einladungsmail** (SMTP vorhanden). Offene Registrierung bzw. erlaubte Domains im Workspace aus — wie genau, prüft 0.3.
> 3. **Kein Bypass nötig:** Docmost hat keine nativen Apps (nur Browser), das Problem aus AFFiNE ADR 4 (Nachtrag 04.11.) entsteht nicht. Mobil über den Browser bzw. als PWA hinter Access.
>
> **Konsequenz:** Öffentliche Freigabelinks aus Docmost („Share to web") funktionieren hinter Access nicht. Gewollt; falls je gebraucht, eine eigene Access-Bypass-Policy nur für den Freigabepfad (eigene Entscheidung, siehe „Bewusst zurückgestellt").

## Architekturentscheidung 4: Backup in drei Schichten, Off-site als Sidecar

> **Problemstellung.** Trident hängt ein iSCSI-Volume nicht in einen zweiten Pod ein (`already mounted`, OpenCloud F.2/H.3). Ein Backup-CronJob mit eigenem Pod scheidet daher aus.
>
> **Entscheidung (Muster OpenCloud Architekturentscheidung 7 und H.3):**
>
> | Schicht | Was | Wiederherstellung |
> |---|---|---|
> | 1. QNAP-Snapshots (täglich, 14 Tage) | LUN von `docmost-storage` | Vollständig, LUN zurückrollen |
> | 2. Off-site, nächtlich, **rclone crypt** → Storage Box, Sub-Account `u620152-sub4`, als **Sidecar `offsite` im Docmost-Pod** | `/app/data/storage`; geänderte/gelöschte Dateien 30 Tage im Archiv (`--backup-dir`) | Anhänge vollständig |
> | 3. Barman (bestehend) | DB `docmost` | PITR |
>
> - **Skripte aus OpenCloud übernehmen** (`loop.sh`, `takt.sh`, `offsite.sh` mit Schalter `an`/`aus`), vereinfacht: keine Ausschlüsse außer `lost+found`, kein Config-PVC, keine `--links`.
> - **Lauf um `00:47` UTC** (01:47 MEZ): vor OpenCloud (01:17 UTC) und Paperless, damit sich die Läufe die zehn Verbindungen der Storage Box nicht teilen.
> - **Eigener Sub-Account**, damit ein Fehler in einem Skript nie die Backups anderer Apps erreicht; Ziel ist ein Unterverzeichnis (OpenCloud-Stolperstein 13).
> - **Bewusst akzeptiert:** crash-konsistent, RPO 24 h; Datenbank (Barman, laufend) und Anhänge (nachts) können bis zu einem Tag auseinanderliegen — im schlimmsten Fall zeigt eine Seite ein Bild, das es im Anhang-Stand noch nicht gibt.
> - **Restart-Folge:** Ein Tag-Bump von rclone startet den Docmost-Pod neu. Bei Docmost dauert ein Lauf Minuten, nicht Tage wie bei OpenCloud → **keine** Freigabepflicht im Dependency Dashboard, normaler Pull Request.

## Architekturentscheidung 5: Renovate-Regel ab dem ersten Tag

> Docmost ist vor 1.0: **Minor-Versionen können brechen** (0.98.0 hat Shell und `curl` aus dem Image entfernt und den Startbefehl geändert). Deshalb:
> - Nur reine `X.Y.Z`-Tags (nie `latest`), keine Automerge.
> - Vor jedem Merge die Release-Notes lesen; Datenbank-Migrationen laufen beim Start (0.4 bestätigt das) → bei Minor vorher On-Demand-Backup von `pantheon-pg` (wie Keycloak-Regel).
> - Redis und rclone: normale Pull Requests ohne Sonderregel.

## Architekturentscheidung 6: AFFiNE wird ersetzt, nicht parallel betrieben

> **Problemstellung.** Docmost ist ein Wiki mit eingebetteten Zeichnungen (Excalidraw, draw.io), **kein unendliches, gemeinsam live bearbeitetes Canvas** wie AFFiNE Edgeless. AFFiNE-Whiteboards lassen sich nach dem Stand der Recherche nur als Bild (PNG) exportieren, nicht als bearbeitbare Zeichnung.
>
> **Entscheidung (Rico, 17.12.2026):** Docmost ersetzt AFFiNE vollständig. Daraus folgt:
> 1. ~~**Dokumente** ziehen per Markdown-/HTML-Export und Docmost-Import um (G.2).~~ Entfällt: Greenfield (Entscheidung 11, 21.12.2026).
> 2. ~~**Whiteboards** werden als PNG archiviert und die **noch genutzten** in Excalidraw-Blöcken in Docmost neu angelegt (G.3).~~ Entfällt: Greenfield; benötigte Zeichnungen entstehen neu in Docmost.
> 3. **Live-Test zu zweit** (G.4) prüft, ob gemeinsames Zeichnen in Docmost für die Arbeitsweise reicht. Fällt er durch: anhalten, Rico entscheidet (AFFiNE nur fürs Whiteboard behalten oder Abstriche hinnehmen).
> 4. **Abbau erst nach Entscheidungstor** (Block H) und **nach einem Schlussarchiv** von AFFiNE-Datenbank und -Blobs. Grund: `reclaimPolicy: Delete` — sobald Flux den Namespace `affine` entfernt, löscht Trident das PVC **und die LUN**.

---

## Repository-Struktur

```
clusters/pantheon/
└── apps-docmost.yaml                ← Flux-Kustomization (Schalter, erst Block D)

infrastructure/controllers/databases/pantheon-pg/
├── docmost-db-role-secret.yaml      ← SOPS (Namespace databases) — Rico, Block A
├── docmost-role.yaml                ← DatabaseRole
├── docmost-database.yaml            ← Database
└── kustomization.yaml               ← drei Einträge ergänzen

apps/pantheon/docmost/
├── kustomization.yaml
├── UPSTREAM.md                      ← Ergebnisse aus Teil 0 (Tag, UID, Variablen)
├── namespace.yaml
├── docmost-secret.yaml              ← SOPS: db-password, app-secret — Rico, Block A
├── docmost-smtp-secret.yaml         ← SOPS: smtp-password — Rico, Block A
├── pvc.yaml                         ← docmost-storage (qnap-iscsi, 10 Gi)
├── redis.yaml
├── deployment.yaml                  ← docmost + Sidecar offsite
├── service.yaml
├── httproute.yaml
└── backup/
    ├── docmost-offsite-secret.yaml  ← SOPS: rclone.conf, id_ed25519 — Rico, Block A
    └── script.yaml                  ← ConfigMap docmost-offsite-script (schalter, loop, takt, offsite)

renovate.json                        ← packageRule docmost/docmost (Block C)
```

---

# Teil 0 — Vorab-Checks und Upstream-Abgleich *(Claude Code, ~25 Min)*

## 0.0 — Start

```bash
cd ~/k8s-cluster && git status -sb && git pull --rebase
grep -n "Block I" docs/rezepte/rezept-opencloud-pantheon.md | head -3
# Erwartung: Block I im Blockplan mit ✅ — sonst STOPP (sequenzielle Vorhaben)
```

Claude Code stellt in `CLAUDE.md` → „Laufendes Vorhaben" auf dieses Rezept um (OpenCloud-Stand als einen Satz behalten, Verweis auf Block J) und committet zusammen mit dem Rezept: `docs(docmost): start docmost recipe`.

## 0.1 — Version und Tag

```bash
# 1. Neuestes stabiles Release
curl -sI https://github.com/docmost/docmost/releases/latest | grep -i '^location'
# Erwartung: .../releases/tag/v0.98.x oder neuer

# 2. Gibt es den Tag OHNE "v" im Docker Hub, und zeigt latest auf dasselbe Image?
V=0.98.1     # aus Schritt 1, ohne führendes v
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:docmost/docmost:pull" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
for t in latest "$V" "v$V"; do
  printf "%-10s " "$t"
  curl -sI -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.oci.image.index.v1+json" \
    "https://registry-1.docker.io/v2/docmost/docmost/manifests/$t" | grep -iE '^(HTTP|docker-content-digest)' | tr '\n' ' '
  echo
done
# Erwartung: latest und $V mit demselben Digest; v$V vermutlich 404
```

→ `__DOCMOST_TAG__` = Tag in genau der Form, die im Docker Hub existiert. Release-Notes aller Versionen seit 0.98.0 auf „breaking" lesen und Befunde in `UPSTREAM.md` notieren.

## 0.2 — Image-Eigenschaften: Benutzer, Port, Volume

```bash
V=0.98.1
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:docmost/docmost:pull" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
R=https://registry-1.docker.io/v2/docmost/docmost
M=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.oci.image.index.v1+json" "$R/manifests/$V" \
  | python3 -c 'import sys,json;d=json.load(sys.stdin);print([m["digest"] for m in d["manifests"] if m["platform"]["architecture"]=="amd64"][0])')
C=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.oci.image.manifest.v1+json" "$R/manifests/$M" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["config"]["digest"])')
curl -sL -H "Authorization: Bearer $TOKEN" "$R/blobs/$C" \
  | python3 -c 'import sys,json;c=json.load(sys.stdin)["config"];print({k:c.get(k) for k in ("User","ExposedPorts","Volumes","WorkingDir","Cmd","Entrypoint")})'
# Erwartung: ExposedPorts 3000/tcp, Volumes /app/data/storage, Cmd node dist/main
```

> **Benutzer:** Steht dort ein **Name** (z. B. `node`) statt einer Zahl, kann Kubernetes `runAsNonRoot` nicht prüfen und verweigert den Start (`container has runAsNonRoot and image has non-numeric user`). Dann die UID festlegen: Docker-Hardened-Node-Images laufen üblicherweise als `65532` oder `1000` — welche, steht in `/etc/passwd` des Images. Ohne Shell im Image: über die Release-Notes/Dockerfile des Tags (`https://raw.githubusercontent.com/docmost/docmost/v0.98.1/Dockerfile`) oder per Testlauf in D.2 (Fehlermeldung „permission denied" auf `/app/data/storage` zeigt eine falsche UID). → `__DOCMOST_UID__`. Lässt sich keine numerische UID bestimmen: STOPP, Rico entscheidet (Namespace `baseline` mit Begründung).

## 0.3 — Registrierung und Einladungen im Quellcode

Quellen: Doku *User Guide → Authentication* und *Workspace settings*, dazu die Setup- und Signup-Logik im Quellcode des Tags (`apps/server/src/core/auth/` unter `https://github.com/docmost/docmost/tree/v0.98.1/`). **Zu klären und in `UPSTREAM.md` festzuhalten:**
- Gibt es nach dem Setup überhaupt einen öffentlichen Signup-Weg, oder kommen Konten **nur per Einladung**? (Erwartung nach Doku: Einladung durch Admin; „Allowed email domains" erlaubt Selbstbeitritt — muss leer bleiben.)
- Bleibt die Setup-Seite nach dem ersten Workspace gesperrt?

## 0.4 — Migrationen, Health, Umgebungsvariablen

```bash
V=0.98.1
B="https://raw.githubusercontent.com/docmost/docmost/v$V"
curl -s "$B/apps/server/src/main.ts" | grep -niE "migrat|listen|health" | head
curl -s "$B/.env.example" | grep -vE '^\s*$'
# Erwartung: Migrationen beim Start (sonst Plan B: eigener Startbefehl wie im Upstream-Compose)
#            Health unter /api/health; Variablen wie in C.5 verwendet
```

Zusätzlich prüfen: SMTP-Variablen (`SMTP_SECURE=false` für Port 587 mit STARTTLS; gibt es `SMTP_IGNORETLS`?), `FILE_UPLOAD_SIZE_LIMIT` (Voreinstellung laut Doku 50 MB) und ob `IFRAME_EMBED_ALLOWED` für Excalidraw nötig ist (Erwartung: nein, Excalidraw ist eingebaut; `DRAWIO_URL` zeigt standardmäßig auf `embed.diagrams.net` — die Zeichnung läuft im Browser, gespeichert wird in Docmost).

## 0.5 — Cluster-Zustand

```bash
kubectl get httproute -A --no-headers | wc -l
kubectl get gateway -n default pantheon-gateway -o jsonpath='{.status.listeners[*].attachedRoutes}{"\n"}'
# Erwartung: Routen = attachedRoutes je Listener (Cilium-Operator nicht eingefroren)
kubectl get ns docmost 2>&1 | tail -1                 # Erwartung: NotFound
kubectl cnpg psql pantheon-pg -n databases -- -tAc "SELECT 1 FROM pg_database WHERE datname='docmost';"
# Erwartung: leer
kubectl get kustomization -n flux-system apps-affine apps-opencloud
# Erwartung: beide Ready
```

## 0.6 — AFFiNE-Bestandsaufnahme *(Rico und Claude Code)*

```bash
# Größe von Datenbank und Blobs (für Schlussarchiv und Umzugsaufwand)
kubectl cnpg psql pantheon-pg -n databases -- -tAc "SELECT pg_size_pretty(pg_database_size('affine'));"
kubectl get pvc -n affine affine-storage -o jsonpath='{.status.capacity.storage}{"\n"}'
kubectl exec -n affine deploy/affine -c affine -- du -sh /root/.affine/storage
```

> **Entfällt seit 21.12.2026 (Greenfield, Entscheidung 11):** keine Übernahmeliste, keine Exportformate. Es bleiben nur die Größen oben (für das Schlussarchiv H.1).

~~**Rico (mit Partner):** In AFFiNE die Workspaces durchgehen und eine Liste anlegen (nicht im Repository, sondern als erste Seite in Docmost nach E.3): je Dokument/Whiteboard **übernehmen**, **nur archivieren** oder **weg**. Außerdem in einem Dokument und einem Whiteboard das Menü *Export* öffnen und notieren, welche Formate angeboten werden (Markdown, HTML, PDF, PNG, Snapshot) und ob es einen Export für den ganzen Workspace gibt. → Abschnitt „AFFiNE" in `UPSTREAM.md`.~~

### Ergebnisprotokoll Teil 0

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Release / `__DOCMOST_TAG__` | 0.98.x, Tag ohne `v` | ✅ `v0.98.2` (19.12.2026, nur Node 26.15.1 und Sicherheitsupdates) → **`__DOCMOST_TAG__` = `0.98.2`**; `v0.98.2` im Docker Hub 404. Release-Notes 0.98.0–0.98.2: Bruch nur in 0.98.0 (Hardened Image, `node dist/main`), bereits eingeplant; neu in 0.98.1: Linkvorschauen (serverseitiger Abruf, abschaltbar über `DISABLE_LINK_PREVIEWS`) |
| Digest `latest` = Tag | gleich | ✅ beide `sha256:a1cb9a3350daeed0929217df75801962f60ad6552f471f03184eb1e5e5a438e5` |
| Benutzer / `__DOCMOST_UID__` | numerisch, nicht 0 | ✅ `User: 1000` → **`__DOCMOST_UID__` = `1000`**. Veröffentlichtes Image = `Dockerfile.hardened` (`dhi.io/node:26-debian13`, `USER 1000`, `ENV NODE_ENV=production`); das `Dockerfile` im Repository (`node:26-slim`, `USER node`, mit `curl`/`bash`) ist **nicht** das offizielle Image |
| Port / Volume | 3000 / `/app/data/storage` | ✅ `3000/tcp` / `/app/data/storage`; `WorkingDir /app/apps/server`, `Cmd node dist/main` |
| Migrationen beim Start | ja | ✅ `DatabaseModule.onApplicationBootstrap` → `migrateToLatest()` bei `NODE_ENV=production` (im Image gesetzt), vor `listen`. **Abweichung:** Migration `20250729T213756` führt `CREATE EXTENSION IF NOT EXISTS unaccent` und `pg_trgm` aus; `vector` wird nicht gebraucht. In `pantheon-pg` verfügbar: `pg_trgm 1.6`, `unaccent 1.1` |
| Registrierung | nur Einladung, Domains leer | ✅ Community-Quellcode: kein öffentlicher Signup-Endpunkt (`authService.register` nur aus `ee`); `SetupGuard` → 403 „Workspace setup already completed.“ ab dem ersten Workspace; `emailDomains` wird im Community-Code nur beim Annehmen einer Einladung geprüft → in E.3 leer lassen und prüfen |
| Health | `/api/health` | ✅ `/api/health` (Ping Postgres **und** Redis) und zusätzlich `/api/health/live` (ohne Abhängigkeiten, liefert `ok`) |
| Gateway-Routen | gleich | ✅ 9 Routen; `http` 7 (alle ohne `sectionName`), `https` 8 (6 mit `*.rm-it.org` + `keycloak-admin`, `keycloak-master-lan`; `paperless-test` `.pantheon.local` passt nicht zum Listener) — konsistent. Namespace `docmost` NotFound, Datenbank `docmost` fehlt, `apps-affine`/`apps-opencloud` Ready |
| AFFiNE: DB / Blobs | Größen | ✅ DB `affine` 22 MB; PVC `affine-storage` 10 Gi, davon `/root/.affine/storage` 1,9 MB |
| AFFiNE: Exportformate, Workspace-Export | Liste | entfällt — Greenfield (Entscheidung 11, 21.12.2026) |

---

# Block A — Secrets *(Rico, ~20 Min, im eigenen Terminal)*

> Claude Code führt keinen dieser Befehle aus und liest keine Klartexte. Jeder Schritt ist ein eigener Block; Schritte mit Passwort-Eingabe stehen allein.

## A.1 — Datenbank- und App-Secret

```bash
cd ~/k8s-cluster
DOCMOST_DB_PW=$(openssl rand -hex 24)
DOCMOST_APP_SECRET=$(openssl rand -hex 32)
D=infrastructure/controllers/databases/pantheon-pg
A=apps/pantheon/docmost
mkdir -p "$A/backup"
test -e "$D/docmost-db-role-secret.yaml" -o -e "$A/docmost-secret.yaml" && echo "STOPP: Datei existiert schon" || {
cat > "$D/docmost-db-role-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: docmost-db-role
  namespace: databases
type: kubernetes.io/basic-auth
stringData:
  username: docmost
  password: ${DOCMOST_DB_PW}
EOF
cat > "$A/docmost-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: docmost-secret
  namespace: docmost
type: Opaque
stringData:
  db-password: ${DOCMOST_DB_PW}
  app-secret: ${DOCMOST_APP_SECRET}
EOF
sops --encrypt --in-place "$D/docmost-db-role-secret.yaml"
sops --encrypt --in-place "$A/docmost-secret.yaml"
}
unset DOCMOST_DB_PW DOCMOST_APP_SECRET
grep -c 'ENC\[' "$D/docmost-db-role-secret.yaml" "$A/docmost-secret.yaml"
# Erwartung: je Datei >= 2
```

> Vor dem Schreiben mit dem bestehenden `affine-db-role-secret.yaml` vergleichen (`sops -d … | grep -v password`), ob Typ und Label übereinstimmen; bei Abweichung die Form von AFFiNE nehmen.

## A.2 — SMTP-Secret (Passwort aus AFFiNE übernehmen)

```bash
cd ~/k8s-cluster
A=apps/pantheon/docmost
SMTP_PW=$(sops -d --extract '["data"]["mailer-password"]' apps/pantheon/affine/affine-smtp-secret.yaml | base64 -d)
cat > "$A/docmost-smtp-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: docmost-smtp
  namespace: docmost
type: Opaque
stringData:
  smtp-password: ${SMTP_PW}
EOF
sops --encrypt --in-place "$A/docmost-smtp-secret.yaml"
unset SMTP_PW
grep -c 'ENC\[' "$A/docmost-smtp-secret.yaml"
# Erwartung: >= 1
```

> **Warum übernehmen und nicht neu?** Ein Postfach, ein Passwort. Wird es bei IONOS geändert, müssen danach `affine-smtp` (solange AFFiNE läuft), `docmost-smtp` und die OpenCloud-/Keycloak-SMTP-Secrets gemeinsam erneuert werden.

## A.3 — Storage-Box-Sub-Account *(Weboberfläche)*

**Hetzner-Konsole → Storage Box `u620152` → Sub-Accounts → Sub-Account erstellen:** Basisverzeichnis `docmost-backup`, **SSH-Support an**, externe Erreichbarkeit an, Kommentar „Pantheon Docmost Off-site". Erwartet wird `u620152-sub4` — abweichende Nummer notieren und in A.4/A.6 einsetzen. Das Passwort des Sub-Accounts im Passwortmanager als **„Hetzner Storage Box – Sub-Account docmost-backup"** ablegen (wird nur einmal in A.4 gebraucht).

## A.4 — SSH-Schlüssel erzeugen und hinterlegen

```bash
ssh-keygen -t ed25519 -N "" -C "pantheon-docmost-offsite" -f ~/.ssh/id_ed25519_hetzner_docmost
```

Einzeln, fragt nach dem Sub-Account-Passwort aus A.3:

```bash
cat ~/.ssh/id_ed25519_hetzner_docmost.pub | ssh -p 23 u620152-sub4@u620152.your-storagebox.de install-ssh-key
```

```bash
ssh -p 23 -i ~/.ssh/id_ed25519_hetzner_docmost -o PasswordAuthentication=no u620152-sub4@u620152.your-storagebox.de ls
# Erwartung: Login OHNE Passwortabfrage
```

## A.5 — crypt-Passwörter erzeugen

```bash
DOCMOST_CRYPT1=$(openssl rand -hex 32); DOCMOST_CRYPT2=$(openssl rand -hex 32)
echo "Docmost Off-site crypt password:  $DOCMOST_CRYPT1"
echo "Docmost Off-site crypt password2: $DOCMOST_CRYPT2"
```

Beide **jetzt** im Passwortmanager ablegen als **„Docmost Off-site – rclone crypt password"** und **„… password2"** (außerhalb von Pantheon). Ohne sie ist das Off-site-Backup nicht lesbar. Dieselbe Shell für A.6 offen lassen.

## A.6 — Off-site-Secret schreiben

```bash
cd ~/k8s-cluster
B=apps/pantheon/docmost/backup
P1=$(printf '%s' "$DOCMOST_CRYPT1" | rclone obscure -); P2=$(printf '%s' "$DOCMOST_CRYPT2" | rclone obscure -)
{
  cat <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: docmost-offsite
  namespace: docmost
type: Opaque
stringData:
  rclone.conf: |
    [storagebox]
    type = sftp
    host = u620152.your-storagebox.de
    user = u620152-sub4
    port = 23
    key_file = /work/id_ed25519
    shell_type = none
    md5sum_command = none
    sha1sum_command = none

    [offsite]
    type = crypt
    remote = storagebox:docmost
    password = ${P1}
    password2 = ${P2}
    filename_encoding = base64
  id_ed25519: |
EOF
  sed 's/^/    /' ~/.ssh/id_ed25519_hetzner_docmost
} > "$B/docmost-offsite-secret.yaml"
sops --encrypt --in-place "$B/docmost-offsite-secret.yaml"
unset DOCMOST_CRYPT1 DOCMOST_CRYPT2 P1 P2
grep -c 'ENC\[' "$B/docmost-offsite-secret.yaml"
# Erwartung: >= 2
```

> `remote = storagebox:docmost` — **nie die Wurzel des Sub-Accounts** (OpenCloud-Stolperstein 13: ein `sync` auf die Wurzel löscht `.ssh/authorized_keys`). `filename_encoding = base64` gleich von Anfang an (OpenCloud-Stolperstein 41; ein späterer Wechsel macht alles Hochgeladene unlesbar).

**Fortsetzungssatz an Claude Code:** „Secrets für Docmost liegen bereit, weiter mit Block B."

---

# Block B — Datenbank *(Claude Code; Push: Rico gibt frei)*

## B.1 — Prüfung und Manifeste

```bash
grep -c 'ENC\[' infrastructure/controllers/databases/pantheon-pg/docmost-db-role-secret.yaml \
  apps/pantheon/docmost/docmost-secret.yaml apps/pantheon/docmost/docmost-smtp-secret.yaml \
  apps/pantheon/docmost/backup/docmost-offsite-secret.yaml
grep -nE '^\s+(password|db-password|app-secret|smtp-password|rclone\.conf|id_ed25519):' \
  infrastructure/controllers/databases/pantheon-pg/docmost-db-role-secret.yaml apps/pantheon/docmost/*.yaml apps/pantheon/docmost/backup/*.yaml
# Erwartung: jede Wertzeile beginnt mit ENC[
```

`infrastructure/controllers/databases/pantheon-pg/docmost-role.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: DatabaseRole
metadata:
  name: docmost
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: docmost
  ensure: present
  login: true
  passwordSecret:
    name: docmost-db-role
```

`infrastructure/controllers/databases/pantheon-pg/docmost-database.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: docmost
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: docmost
  owner: docmost
  # Docmost-Migration 20250729T213756 legt unaccent und pg_trgm an (Teil 0.4).
  # CNPG legt sie mit Superuser-Rechten an -> die Rolle docmost braucht kein
  # CREATE-EXTENSION-Recht (Muster AFFiNE/vector). pgvector braucht Docmost nicht.
  extensions:
    - name: unaccent
      ensure: present
    - name: pg_trgm
      ensure: present
```

In `infrastructure/controllers/databases/pantheon-pg/kustomization.yaml` anhängen — **Secret und Rolle vor der Datenbank**:

```yaml
  - docmost-db-role-secret.yaml
  - docmost-role.yaml
  - docmost-database.yaml
```

## B.2 — Commit und Verifikation

```bash
kubectl kustomize infrastructure/controllers/databases/pantheon-pg/ > /dev/null && echo BUILD_OK
D=infrastructure/controllers/databases/pantheon-pg
git add "$D/docmost-db-role-secret.yaml" "$D/docmost-role.yaml" "$D/docmost-database.yaml" "$D/kustomization.yaml"
git commit -m "feat(docmost): add database role and database"
git show --stat HEAD                     # Rico zeigen, Freigabe abwarten
git pull --rebase && git push            # erst nach Freigabe
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-databases-cluster
kubectl wait databaserole/docmost -n databases --for=jsonpath='{.status.applied}'=true --timeout=180s
kubectl wait database/docmost -n databases --for=jsonpath='{.status.applied}'=true --timeout=180s
kubectl cnpg psql pantheon-pg -n databases -- -tAc \
  "SELECT d.datname, r.rolname FROM pg_database d JOIN pg_roles r ON r.oid = d.datdba WHERE d.datname='docmost';"
# Erwartung: docmost|docmost
```

> Kurzzeitig `secrets "docmost-db-role" is forbidden` ist der bekannte RBAC-Wettlauf (AFFiNE A.3) — selbstheilend, die `wait`-Befehle decken ihn ab.

---

# Block C — App-Manifeste *(Claude Code; Push: Rico gibt frei)*

> Wirkt erst mit Block D (`clusters/pantheon/apps-docmost.yaml`). Platzhalter aus `UPSTREAM.md` einsetzen.

## C.1 — `UPSTREAM.md` und Namespace

`apps/pantheon/docmost/UPSTREAM.md`: Ergebnisprotokoll Teil 0 (Tag, Digest, UID, Variablen, Registrierungsweg) — ohne Geheimnisse.

`namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: docmost
  labels:
    # Docmost läuft als Nicht-root (UID __DOCMOST_UID__, Teil 0.2), Redis als 999, rclone ohne Privilegien.
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/warn: restricted
```

## C.2 — PVC

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: docmost-storage
  namespace: docmost
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: qnap-iscsi
  resources:
    requests:
      storage: 10Gi      # Anhänge und Zeichnungen; erweiterbar (allowVolumeExpansion: true)
```

## C.3 — Redis

Wie `apps/pantheon/affine/redis.yaml` (Namen `docmost-redis`, Namespace `docmost`), Unterschied nur in `args`:

```yaml
          # Upstream-Compose: noeviction, damit Warteschlangen-Jobs nie verdrängt werden.
          # Keine Persistenz (wie AFFiNE): Nach einem Neustart gehen nur offene Jobs (z. B. eine
          # gerade wartende Mail) verloren; Seiten liegen in PostgreSQL.
          args: ["--save", "", "--appendonly", "no", "--maxmemory-policy", "noeviction"]
```

Sicherheitskontext von AFFiNE übernehmen und `seccompProfile: RuntimeDefault` auf Pod-Ebene ergänzen (`restricted`).

## C.4 — Off-site-Skript

`backup/script.yaml`: ConfigMap `docmost-offsite-script` als Kopie von `apps/pantheon/opencloud/backup/script.yaml`, mit diesen Änderungen:

| Stelle | OpenCloud | Docmost |
|---|---|---|
| `schalter` | `an` | `an` |
| `loop.sh`, `takt.sh` | — | unverändert |
| `offsite.sh backup` | `/data` mit Ausschlüssen und `--links`, dazu `/config` | nur `rclone sync /data offsite:data --exclude "/lost+found/**" --backup-dir "offsite:archive/$DAY/data" --transfers 4 --checkers 4 --retries 5 --low-level-retries 20 --stats 15m --stats-one-line --stats-log-level NOTICE`; **kein** `--bwlimit` (kleine Datenmenge, nachts) |
| Archiv-Aufräumen, `last-success` | — | unverändert |
| `offsite.sh verify` | Config-Datei + erste Datei > 1 MiB | erste beliebige Datei: `F=$(cd /data && find . -type f ! -path "./lost+found/*" \| head -1)`, leer → `RESTORE_DATA_KEINE_DATEI` und `exit 1`; Hashvergleich wie bei OpenCloud → `RESTORE_DATA_OK` |
| Kopfkommentar | Rezept OpenCloud H.3 | Rezept Docmost Architekturentscheidung 4 / C.4 |

## C.5 — Deployment

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: docmost
  namespace: docmost
spec:
  replicas: 1
  strategy:
    type: Recreate            # RWO-iSCSI-Volume: nie zwei Pods gleichzeitig
  selector:
    matchLabels:
      app: docmost
  template:
    metadata:
      labels:
        app: docmost
      annotations:
        # Anheben, wenn loop.sh geändert wird (Schalter, takt.sh, offsite.sh wirken ohne Neustart)
        pantheon.rm-it.org/config-revision: "1"
    spec:
      enableServiceLinks: false
      securityContext:
        runAsNonRoot: true
        runAsUser: __DOCMOST_UID__
        runAsGroup: __DOCMOST_UID__
        fsGroup: __DOCMOST_UID__
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: docmost
          # renovate: datasource=docker depName=docker.io/docmost/docmost
          image: docker.io/docmost/docmost:__DOCMOST_TAG__
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 3000
          env:
            - name: APP_URL
              value: https://wiki.rm-it.org
            - name: APP_SECRET
              valueFrom:
                secretKeyRef: { name: docmost-secret, key: app-secret }
            # Reihenfolge wichtig: $(DOCMOST_DB_PASSWORD) wird nur expandiert,
            # wenn die Variable VOR DATABASE_URL steht (AFFiNE-Stolperstein 3).
            - name: DOCMOST_DB_PASSWORD
              valueFrom:
                secretKeyRef: { name: docmost-secret, key: db-password }
            - name: DATABASE_URL
              value: postgresql://docmost:$(DOCMOST_DB_PASSWORD)@pantheon-pg-rw.databases.svc.cluster.local:5432/docmost?schema=public
            - name: REDIS_URL
              value: redis://docmost-redis:6379
            - name: STORAGE_DRIVER
              value: local
            - name: FILE_UPLOAD_SIZE_LIMIT
              value: 50mb
            - name: DISABLE_TELEMETRY
              value: "true"
            # Linkvorschauen (seit 0.98.1): der Server ruft eingefügte URLs selbst ab -> aus (Rico, 21.12.2026).
            - name: DISABLE_LINK_PREVIEWS
              value: "true"
            # Systemmails über IONOS (wie AFFiNE ADR 5): 587 = STARTTLS, daher SMTP_SECURE=false.
            - name: MAIL_DRIVER
              value: smtp
            - name: SMTP_HOST
              value: smtp.ionos.de
            - name: SMTP_PORT
              value: "587"
            - name: SMTP_SECURE
              value: "false"
            - name: SMTP_USERNAME
              value: noreply@rm-it.org
            - name: SMTP_PASSWORD
              valueFrom:
                secretKeyRef: { name: docmost-smtp, key: smtp-password }
            - name: MAIL_FROM_ADDRESS
              value: noreply@rm-it.org
            - name: MAIL_FROM_NAME
              value: Pantheon Wiki
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: storage
              mountPath: /app/data/storage
          # Das Image hat seit 0.98.0 keine Shell und kein curl -> nur HTTP-Probes.
          readinessProbe:
            httpGet: { path: /api/health, port: 3000 }
            periodSeconds: 15
          startupProbe:
            httpGet: { path: /api/health, port: 3000 }
            periodSeconds: 10
            failureThreshold: 30       # Migrationen beim ersten Start: bis 5 Minuten
          # Liveness ohne Abhängigkeiten: /api/health pingt Postgres und Redis; ein kurzer
          # Ausfall von pantheon-pg soll Docmost nicht neu starten (Teil 0.4, Rico 21.12.2026).
          livenessProbe:
            httpGet: { path: /api/health/live, port: 3000 }
            periodSeconds: 30
            failureThreshold: 5
          resources:
            requests: { memory: 384Mi, cpu: 100m }
            limits: { memory: 1Gi }
        # Off-site-Backup (Architekturentscheidung 4): Trident hängt das iSCSI-Volume nicht in einen
        # zweiten Pod ein, daher Sidecar. Lauf dauert Minuten; ein Tag-Bump ist unkritisch.
        - name: offsite
          # renovate: datasource=docker depName=docker.io/rclone/rclone
          image: docker.io/rclone/rclone:__RCLONE_TAG__
          imagePullPolicy: IfNotPresent
          command: ["/bin/sh", "/script/loop.sh"]
          env:
            - name: RUN_AT
              value: "00:47"             # UTC = 01:47 MEZ, vor OpenCloud (01:17 UTC) und Paperless
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - { name: storage, mountPath: /data, readOnly: true }
            - { name: offsite-secret, mountPath: /secret, readOnly: true }
            - { name: offsite-script, mountPath: /script, readOnly: true }
            - { name: offsite-work, mountPath: /work }
          resources:
            requests: { memory: 64Mi, cpu: 25m }
            limits: { memory: 256Mi }
      volumes:
        - name: storage
          persistentVolumeClaim:
            claimName: docmost-storage
        - name: offsite-secret
          secret:
            secretName: docmost-offsite
            defaultMode: 0440            # mit fsGroup 1000 lesbar; das Skript kopiert und setzt 600 (wie OpenCloud)
        - name: offsite-script
          configMap:
            name: docmost-offsite-script
        - name: offsite-work
          emptyDir: {}
```

> `__RCLONE_TAG__` = derselbe Tag wie im OpenCloud-Deployment (`grep 'rclone/rclone:' apps/pantheon/opencloud/opencloud/deployment.yaml`). Variablennamen und Werte nach 0.4 abgleichen; weicht etwas ab, gilt der Quellcode und die Abweichung kommt ins Changelog.
>
> **Secret-Modus und Nicht-root:** `defaultMode: 0440` (seit 1.4, wie OpenCloud): Die Dateien gehören root, Gruppe `fsGroup` 1000; mit `0400` könnte rclone als UID 1000 sie nicht lesen. Das Skript kopiert Konfiguration und Schlüssel nach `/work` und setzt dort `600`.

## C.6 — Service, HTTPRoute, Kustomization

`service.yaml`: Service `docmost`, Port 80 → `targetPort: 3000`, Selektor `app: docmost`.

`httproute.yaml`: wie `apps/pantheon/affine/httproute.yaml`, Hostname `wiki.rm-it.org`, Backend `docmost:80`, `parentRefs` ohne `sectionName` (HTTP-Listener für den Tunnel, HTTPS-Listener fürs LAN). **Seit 1.6 mit zwei Regeln** (Stolperstein 1): Anfragen mit `Content-Type` (Header-Match `RegularExpression` `.+`) unverändert; Anfragen ohne `Content-Type` bekommen per `RequestHeaderModifier` `text/plain`.

`kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - namespace.yaml
  - docmost-secret.yaml
  - docmost-smtp-secret.yaml
  - backup/docmost-offsite-secret.yaml
  - backup/script.yaml
  - pvc.yaml
  - redis.yaml
  - deployment.yaml
  - service.yaml
  - httproute.yaml
```

## C.7 — Renovate-Regel

In `renovate.json` → `packageRules`, nach der AFFiNE-Regel:

```json
    {
      "description": "Docmost: nur reine X.Y.Z-Tags (nie latest). Vor 1.0 koennen Minor-Versionen brechen (0.98.0: Image ohne Shell und curl, neuer Startbefehl). Datenbank-Migrationen laufen beim Start -> vor Minor-Updates Release-Notes lesen und On-Demand-Backup von pantheon-pg (Rezept Docmost, Architekturentscheidung 5). Kein Automerge.",
      "matchPackageNames": ["docker.io/docmost/docmost"],
      "allowedVersions": "/^\\d+\\.\\d+\\.\\d+$/"
    },
```

```bash
python3 -m json.tool renovate.json > /dev/null && echo JSON_OK
```

## C.8 — Build-Check und Commit

```bash
kubectl kustomize apps/pantheon/docmost/ > /dev/null && echo BUILD_OK
grep -rn "__" apps/pantheon/docmost/*.yaml apps/pantheon/docmost/backup/script.yaml || echo KEINE_PLATZHALTER
git add apps/pantheon/docmost/ renovate.json
git status -s apps/pantheon/docmost/            # nur erwartete Dateien
git commit -m "feat(docmost): add app manifests, offsite sidecar and renovate rule"
git show --stat HEAD                            # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
```

> `git add apps/pantheon/docmost/` ist hier zulässig, weil das Verzeichnis ausschließlich Dateien dieses Schritts enthält — vorher mit `git status -s` bestätigen.

---

# Block D — Rollout und interne Verifikation *(Claude Code; Push: Rico gibt frei)*

## D.1 — Flux-Kustomization

`clusters/pantheon/apps-docmost.yaml`: Kopie von `apps-affine.yaml` mit `name: apps-docmost` und `path: ./apps/pantheon/docmost`.

```bash
git add clusters/pantheon/apps-docmost.yaml
git commit -m "feat(docmost): enable flux kustomization"
git show --stat HEAD                            # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization apps-docmost
```

## D.2 — Pods, Migrationen, Health

```bash
kubectl rollout status deploy/docmost-redis -n docmost --timeout=120s
kubectl rollout status deploy/docmost -n docmost --timeout=600s
kubectl get pod -n docmost -l app=docmost        # Erwartung: 2/2 Running
kubectl logs -n docmost deploy/docmost -c docmost --tail=40 | grep -iE "migrat|error|listen|started"
# Erwartung: Migrationen ausgeführt, keine Fehler, Server lauscht auf 3000
# Docmost hat keine Shell -> Health über den Sidecar (gleicher Pod, busybox-wget im rclone-Image)
# 127.0.0.1 statt localhost: busybox löst localhost als ::1 auf, Docmost lauscht nur auf IPv4 (1.5)
kubectl exec -n docmost deploy/docmost -c offsite -- wget -qO- http://127.0.0.1:3000/api/health; echo
kubectl exec -n docmost deploy/docmost -c offsite -- wget -qO- http://docmost.docmost.svc.cluster.local/api/health; echo
# Erwartung: zweimal eine Antwort ohne Fehler (Pod direkt und über den Service)
kubectl cnpg psql pantheon-pg -n databases -- -d docmost -tAc "SELECT count(*) FROM information_schema.tables WHERE table_schema='public';"
# Erwartung: Zahl > 10 (Schema angelegt)
kubectl logs -n docmost deploy/docmost -c offsite --tail=5 | grep -v 'host key'
# Erwartung: "== Lauf beginnt …" und "== Lauf fertig …" (leeres Verzeichnis, Sekunden)
```

> **Signaturen:** `permission denied` auf `/app/data/storage` → UID/`fsGroup` falsch (Teil 0.2). `password authentication failed` → Reihenfolge der Variablen oder Secrets weichen ab. `ECONNREFUSED …:6379` → Redis-Service-Name. `runAsNonRoot … non-numeric user` → `runAsUser` fehlt. Jeweils anhalten, Befund nennen, Vorschlag machen.

### Ergebnisprotokoll Block D

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Rollout Redis / Docmost | erfolgreich | ✅ 21.12.2026: beide ausgerollt, Pod `docmost` 2/2, 0 Neustarts; PVC `docmost-storage` Bound, 10 Gi |
| Migrationen | ausgeführt, keine Fehler | ✅ 68× „executed successfully“, „Nest application successfully started“, lauscht auf 3000 |
| `/api/health` direkt / über Service | ok | ✅ über den Service `database up`, `redis up`; direkt mit `127.0.0.1` ok. **Abweichung:** `localhost` → `Connection refused` (busybox nimmt `::1`, Docmost lauscht nur auf `0.0.0.0` IPv4) — Befehl korrigiert |
| Schema | > 10 Tabellen | ✅ 57 |
| Off-site-Erstlauf | beginnt / fertig | ✅ 09:56:10–09:56:13 UTC, `last-success` geschrieben, nächster Lauf 22.12.2026 00:47 UTC |
| Route / Gateway | Accepted | ✅ `Accepted=True`, `ResolvedRefs=True`; `http` 7→8, `https` 8→9 |

---

# Block E — Externer Zugang, Workspace, Partner *(⏸ HALT, Rico, ~20 Min)*

> **E.1 bis E.3 ohne Pause hintereinander** — zwischen DNS-Eintrag und Setup ist die Setup-Seite für jede von Access freigegebene Adresse offen.

> **⏸ HALT [Rico]**
>
> **E.1 — Access-Application** *(Cloudflare Zero Trust → Access → Applications → Add → Self-hosted)*: Name `Docmost`, Domain `wiki.rm-it.org`, Session 24 h, Identity Provider One-time PIN. Policy `docmost-allow` (Action **Allow**, Include **Emails**: nur Ricos Adresse) **der Application zuordnen** und speichern (AFFiNE-Stolperstein 11).
>
> **E.2 — DNS-Route:**
> ```bash
> cloudflared tunnel route dns pantheon-apps wiki.rm-it.org
> ```
>
> **E.3 — Setup sofort:** `https://wiki.rm-it.org` → OTP → Setup-Seite: Workspace „Pantheon", Rico als Eigentümer mit langem Passwort (Passwortmanager: **„Docmost – Rico (Workspace-Eigentümer)"**). Danach in den Workspace-Einstellungen prüfen: erlaubte E-Mail-Domains **leer**, Einladungen nur durch Admins (Feldnamen aus 0.3).
>
> **E.4 — Partner:** Access-Policy `docmost-allow` um die Adresse des Partners ergänzen; in Docmost *Einstellungen → Mitglieder → Einladen* mit Rolle **Admin** oder **Member** (Rico entscheidet). Partner nimmt die Einladungsmail an.
>
> **Fortsetzungssatz:** „Docmost-Workspace steht, Partner eingeladen, weiter mit E.5."

## E.5 — Gegenproben *[Claude Code]*

```bash
curl -sI https://wiki.rm-it.org/ | grep -iE '^(HTTP|location)'
# Erwartung: HTTP/2 302 auf …cloudflareaccess.com (ohne Anmeldung kein Zugriff)
curl -sI https://affine.rm-it.org/ | head -1
# Gegenprobe: AFFiNE unverändert (Bypass) -> HTTP/2 200
kubectl logs -n docmost deploy/docmost -c docmost --since=30m | grep -iE "mail|smtp" | tail -5
# Erwartung: Versand der Einladung ohne Fehler
```

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Access vor Docmost | 302 auf Access | ✅ 21.12.2026: HTTP/2 302 auf `rm-it.cloudflareaccess.com`; AFFiNE unverändert 200 |
| Setup gesperrt nach E.3 | zweiter Aufruf zeigt Login, kein Setup | ✅ `POST /api/auth/setup` → 403 „Workspace setup already completed.“; DB: 1 Workspace „Pantheon“, `email_domains` leer (`{}`), 1 Benutzer `owner` |
| Einladungsmail angekommen | ja, Absender `Pantheon Wiki <noreply@rm-it.org>` | ✅ 21.12.2026: Einladung angenommen; Redis `bull:{email-queue}` 2 completed, 0 failed |
| Partner angemeldet | ja | ✅ 21.12.2026 13:10 UTC: Konto `member`, Passwort gesetzt, E-Mail bestätigt; offene Einladungen 0. Im Space „Klarteo“ Rolle `admin` — **gewollt (Rico, 21.12.2026)** |
| Passwort-Reset per Mail (Partner) | Mail kommt an | ⏭ bewusst nicht getestet (Rico, 21.12.2026); SMTP-Versand durch Einladung und Bestätigung belegt |

---

# Block F — Backup *(1 HALT)*

## F.1 — Bestandsaufnahme *[Claude Code]*

```bash
pv=$(kubectl get pvc -n docmost docmost-storage -o jsonpath='{.spec.volumeName}')
echo "docmost-storage $pv $(kubectl get pv "$pv" -o jsonpath='{.spec.csi.volumeAttributes.internalName}')"
```

## F.2 — ⏸ HALT: Snapshots und Testdatei *(Rico, ~5 Min)*

> **⏸ HALT [Rico]**
> 1. **QNAP → Speicher & Snapshots** → LUN aus F.1: Snapshot-Zeitplan **täglich, 14 Tage**.
> 2. In Docmost eine Seite „Backup-Probe" mit einem Bild und einem Excalidraw-Block anlegen (damit die Restore-Probe eine Datei findet).
>
> **Fortsetzungssatz:** „Snapshots eingerichtet, Testseite angelegt, weiter mit F.3."

## F.3 — Off-site-Lauf und Restore-Probe *[Claude Code]*

Nach dem nächsten Nachtlauf (00:47 UTC), zu Beginn der Folgesitzung:

```bash
kubectl logs -n docmost deploy/docmost -c offsite --tail=10 | grep -v 'host key'
# Erwartung: "== Lauf fertig …" nach 00:47 UTC des Folgetags
kubectl exec -n docmost deploy/docmost -c offsite -- env MODE=verify sh /script/offsite.sh 2>&1 | grep -v 'host key'
# Erwartung: "letzter Erfolg: <heute>", Ordner data, RESTORE_DATA_OK
# (archive/<Tag>/data entsteht erst, wenn eine Datei geändert oder gelöscht wurde)
```

> F.3 ist der einzige Schritt, der auf die Nacht wartet. Der Nachmittag endet nach F.2; F.3 erledigt Claude Code am Beginn der nächsten Sitzung.

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| LUN-Name | — | ✅ 21.12.2026: `a2a2b4a4359a4e0ca7e8b0bf587cb605` (PV `pvc-a2a2b4a4-359a-4e0c-a7e8-b0bf587cb605`) |
| QNAP-Snapshot-Zeitplan | täglich, 14 Tage | ✅ 21.12.2026 laut Rico eingerichtet (QNAP-Oberfläche, von Claude Code nicht prüfbar) |
| Erstlauf / Nachtlauf | „Lauf fertig" | Erstlauf ✅ 21.12.2026 09:56 UTC (leer); Nachtlauf ✅ 22.12.2026 00:47:18–00:47:21 UTC, 291,7 KiB übertragen, 0 Fehler im Log |
| `last-success` bei Hetzner | vorhanden | ✅ `2026-12-22T00:47:20Z` (Verify-Modus); oberste Ebene enthält nur `data`, `archive` noch nicht angelegt (nichts geändert oder gelöscht) |
| Restore-Probe | `RESTORE_DATA_OK` | ✅ 22.12.2026 08:28 UTC `RESTORE_DATA_OK`. Testseite „Backup-Probe“ angelegt: PNG 265 KB und Excalidraw-SVG 33 KB in DB und PVC (336 KB) — Upload über den Tunnel funktioniert · Wiederholung ✅ 30.12.2026 `RESTORE_DATA_OK` (letzter Erfolg `2026-12-30T00:47:26Z`); 8 Nachtläufe in Folge (23.–30.12.) mit `Lauf fertig` und `last-success`, Barman-Base-Backups täglich *completed* (für Torbedingung 4 in Block H; die Probe ist am 04.01.2027 fünf Tage alt) |
| Barman: DB `docmost` im nächsten Base-Backup | ja (`kubectl get backup -n databases` nach der Nacht) | ✅ `pantheon-pg-backup-20261222020000` completed (02:00:00–02:00:18 UTC), nach Anlage der Datenbank am 21.12.2026 09:51 UTC; das Base-Backup ist physisch und enthält damit alle Datenbanken des Clusters |

## F.4 — Wiederherstellungs-Stufen (beschrieben)

| Szenario | Weg |
|---|---|
| Seite versehentlich gelöscht/geändert | Docmost-Papierkorb bzw. Seitenhistorie |
| Anhang verloren | QNAP-Snapshot (LUN klonen) oder `offsite:archive/<Tag>/data` |
| PVC/LUN defekt, QNAP lebt | QNAP-Snapshot zurückrollen (Docmost vorher auf 0 skalieren — per Commit `replicas: 0`) |
| QNAP verloren | Neue Instanz nach diesem Rezept, DB per Barman-PITR auf den Zeitpunkt des letzten `last-success`, `offsite:data` nach `/app/data/storage` zurückspielen (gleiche crypt-Passwörter, `filename_encoding = base64`) |

---

# Block G — Greenfield-Start und Live-Test *(Rico und Partner; Claude Code prüft)*

> **Seit 21.12.2026 (Entscheidung 11):** kein Umzug aus AFFiNE. G.2, G.3 und G.5 entfallen und bleiben nur zur Nachvollziehbarkeit durchgestrichen stehen.

## G.1 — Struktur anlegen

Spaces nach Bedarf anlegen (z. B. je Kunde/Thema). Keine Übernahmeliste.

**Ist 21.12.2026:** Space „Klarteo“ (Rico und Partner, beide `admin`) mit ersten Seiten angelegt; 14 Seiten im Workspace.

## G.2 — ~~Dokumente~~ *(entfällt, Greenfield)*

1. In AFFiNE je Dokument *Export → Markdown* (oder HTML, wenn Tabellen/Datenbanken darin sind; Formate aus 0.6). Bei mehreren Dateien: als ZIP bündeln.
2. In Docmost im Ziel-Space *Import → Markdown/HTML* bzw. *ZIP*.
3. Stichprobe je Dokument: Überschriften, Listen, Bilder, Links. Fehlende Bilder von Hand nachziehen; interne AFFiNE-Links zeigen ins Leere und werden in Docmost neu gesetzt.

## G.3 — ~~Whiteboards~~ *(entfällt, Greenfield)*

1. Jedes Whiteboard in AFFiNE als **PNG** exportieren (Archiv, G.5).
2. **Nur die noch genutzten** in Docmost neu anlegen: Seite mit Excalidraw-Block (frei zeichnen, Notizzettel, Pfeile) oder draw.io (Diagramme). Das PNG als Bild darunter legen, bis die Neuanlage fertig ist.

## G.4 — Live-Test zu zweit *(das eigentliche Ziel)*

Beide gleichzeitig: dieselbe Seite bearbeiten (Cursor des anderen sichtbar), Kommentar mit Erwähnung, eine Excalidraw-Zeichnung nacheinander ändern, Bild hochladen, Seite in Todoist verlinken und aus Todoist öffnen.

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Gleichzeitiges Bearbeiten einer Seite | ohne Konflikt | ✅ 21.12.2026: „2026-12-21 Gründertreffen“ mit 2 Bearbeitern, Speicherstände beider abwechselnd (16:44/16:51/16:57 UTC), keine Fehler |
| Gemeinsames Arbeiten an einer Zeichnung | für die Arbeitsweise ausreichend | ✅ 21.12.2026 laut Rico und Partner (in der Datenbank kein geänderter Zeichnungsanhang nachweisbar) |
| Erwähnung erzeugt Benachrichtigung | ja | ✅ 21.12.2026 laut Rico (in der Datenbank 0 Kommentare und keine Erwähnungs-Benachrichtigung nachweisbar) |
| Link aus Todoist öffnet die Seite (nach Access-Anmeldung) | ja | ✅ 21.12.2026 laut Rico (außerhalb des Clusters, nicht prüfbar) |
| Mobil im Browser nutzbar | ja | ✅ 21.12.2026 laut Rico |

> **Fällt „Gemeinsames Arbeiten an einer Zeichnung" durch: STOPP.** Befund beschreiben; Rico entscheidet, ob AFFiNE fürs Whiteboard bleibt (dann Block H nur für Dokumente) oder die Einschränkung akzeptiert wird. Nachtrag in Architekturentscheidung 6.

## G.5 — ~~Exporte archivieren~~ *(entfällt, Greenfield)*

Alle Exporte aus G.2/G.3 (Markdown, HTML, PNG) als ZIP in **OpenCloud** ablegen, Ordner `Archiv/AFFiNE/` — damit liegen sie im OpenCloud-Off-site-Backup.

---

# Block H — Entscheidungstor und Abbau von AFFiNE *(Rico entscheidet; 2 HALTs)*

**Erst wenn alle Punkte erfüllt sind:**

| # | Bedingung | Nachweis |
|---|---|---|
| 1 | ≥ 14 Tage Alltag beider Partner nur mit Docmost | Einschätzung Rico und Partner |
| 2 | ~~Liste aus G.1 vollständig~~ — entfällt (Greenfield, Entscheidung 11); stattdessen: Rico und Partner bestätigen, dass in AFFiNE nichts mehr gebraucht wird | Einschätzung Rico und Partner |
| 3 | Live-Test G.4 grün | Ergebnisprotokoll G |
| 4 | Off-site ≥ 7 Nächte in Folge erfolgreich, Restore-Probe ≤ 7 Tage alt | `kubectl logs -n docmost deploy/docmost -c offsite \| grep '== Lauf'` |
| 5 | Barman-Base-Backup nach dem letzten AFFiNE-Arbeitstag vorhanden | `kubectl get backup -n databases` |

## H.1 — ⏸ HALT: Schlussarchiv *(Rico, im eigenen Terminal)*

> **Warum vor dem Abbau?** `reclaimPolicy: Delete`: Mit dem Prune des Namespace `affine` löscht Trident die Blob-LUN endgültig. Die Datenbank bleibt bis H.4 bestehen, liegt dann aber nur noch so lange in Barman, wie dessen Aufbewahrung reicht.

> **⏸ HALT [Rico]**
> ```bash
> ARCHIV=~/Archiv/affine-schluss-$(date +%F)
> mkdir -p "$ARCHIV"
> # 1. Blobs (Bilder, Anhänge) als tar aus dem laufenden AFFiNE-Pod
> kubectl exec -n affine deploy/affine -c affine -- tar -C /root/.affine -czf - storage > "$ARCHIV/affine-storage.tar.gz"
> # 2. Datenbank als Dump aus dem Primary von pantheon-pg
> P=$(kubectl get cluster pantheon-pg -n databases -o jsonpath='{.status.currentPrimary}')
> kubectl exec -n databases "$P" -c postgres -- pg_dump -Fc -d affine > "$ARCHIV/affine.dump"
> ls -la "$ARCHIV"; tar -tzf "$ARCHIV/affine-storage.tar.gz" | wc -l
> # Erwartung: beide Dateien > 0 Byte; Blobs ≈ 1,9 MB (Bestand 0.6, 21.12.2026)
> ```
> Danach den Ordner nach OpenCloud `Archiv/AFFiNE/` hochladen (liegt dann im OpenCloud-Off-site-Backup) und lokal löschen.
>
> **Fortsetzungssatz:** „AFFiNE-Schlussarchiv liegt in OpenCloud, weiter mit H.2."

## H.2 — AFFiNE abbauen *[Claude Code; Push: Rico gibt frei]*

```bash
git rm clusters/pantheon/apps-affine.yaml
git rm -r apps/pantheon/affine/
# renovate.json: AFFiNE-Regel (matchPackageNames ghcr.io/toeverything/affine) entfernen
# apps/pantheon/homepage/configmap.yaml: Kachel AFFiNE durch Docmost ersetzen
#   (href https://wiki.rm-it.org/, siteMonitor http://docmost.docmost.svc.cluster.local/api/health)
#   und pantheon.rm-it.org/config-revision in apps/pantheon/homepage/deployment.yaml anheben
python3 -m json.tool renovate.json > /dev/null && echo JSON_OK
kubectl kustomize apps/pantheon/homepage/ > /dev/null && echo BUILD_OK
git add renovate.json apps/pantheon/homepage/configmap.yaml apps/pantheon/homepage/deployment.yaml
git commit -m "chore(affine): remove affine after migration to docmost"
git show --stat HEAD                     # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl get kustomization -n flux-system apps-affine 2>&1 | tail -1    # Erwartung: NotFound
kubectl get ns affine 2>&1 | tail -1                                     # Erwartung: NotFound (nach Prune)
```

> Die Flux-Kustomization `apps-affine` mit `prune: true` entfernt beim Löschen ihre Objekte — inklusive Namespace und PVC. Deshalb H.1 zuerst.

## H.3 — Außerhalb des Repositorys *(Rico)*

1. Cloudflare: Access-Application `AFFiNE` mit beiden Policies löschen; DNS-Eintrag `affine.rm-it.org` löschen.
2. AFFiNE-Apps auf Mac, iPhone, iPad deinstallieren (auch beim Partner).
3. Passwortmanager: AFFiNE-Einträge archivieren.

## H.4 — ⏸ HALT: Datenbank entfernen *(frühestens nach dem nächsten Wartungsfenster)*

> **⏸ HALT [Rico]** Freigabe, dass das Schlussarchiv lesbar ist (Stichprobe: `pg_restore -l affine.dump | head` und `tar -tzf … | head`).

Claude Code: `affine-database.yaml` und `affine-role.yaml` zuerst auf `ensure: absent` (Database) bzw. `ensure: absent` (Role) setzen, committen, Freigabe, Push, prüfen (`SELECT datname FROM pg_database WHERE datname='affine'` → leer). Im zweiten Commit die drei Dateien und ihre Einträge in der `kustomization.yaml` entfernen. Das SOPS-Secret bleibt in der Git-Historie; die Rolle existiert nicht mehr, es ist wertlos.

## H.5 — Dokumentation *[Claude Code]*

- `docs/rezepte/rezept-affine-pantheon.md`: Status-Hinweis oben „Abgelöst durch Docmost am …, siehe `rezept-docmost-pantheon.md`".
- `CLAUDE.md`: AFFiNE-Satz und Repository-Karte anpassen; Docmost als abgeschlossen oder laufend eintragen.
- Dieses Rezept: Blockplan ✅, Changelog.

---

## Definition of Done

- [ ] `https://wiki.rm-it.org` hinter Access, Workspace mit zwei Konten, Setup gesperrt, Domains leer
- [ ] Systemmails (Einladung, Passwort-Reset) kommen an
- [ ] Datenbank `docmost` in `pantheon-pg`, im Barman-Backup
- [ ] QNAP-Snapshots täglich/14 Tage; Off-site ≥ 7 Nächte; Restore-Probe grün
- [ ] Renovate-Regel aktiv; erster Docmost-Pull-Request wurde nach Release-Notes-Prüfung gemergt
- [ ] AFFiNE-Inhalte übernommen oder archiviert; Schlussarchiv in OpenCloud
- [ ] AFFiNE abgebaut (Repository, Cloudflare, Apps); Datenbank nach H.4 entfernt

## Stolpersteine

### Stolperstein 1 — Leere POSTs über den Tunnel: 415 bei Setup und Login (21.12.2026)

**Symptom:** Über `https://wiki.rm-it.org` zeigt `/` „Something went wrong“ mit „Try again“, `/setup/register` bleibt weiß. HAR: `POST /api/workspace/public` → **415** `FST_ERR_CTP_INVALID_MEDIA_TYPE` (Antwort von Docmost). Docmost-Log ohne Fehler.

**Ursache:** Safari schickt den leeren `POST` mit `Content-Length: 0` und ohne `Content-Type`. `cloudflared` (`protocol: http2`, 2026.12.2) reicht ihn an das Gateway als **`Transfer-Encoding: chunked` ohne Länge und ohne `Content-Type`** weiter (Hubble-L7-Flüsse am Gateway, `cf-ray` passend zur HAR). Fastify wertet das als Body ohne Typ → 415. Nachbau am Gateway: chunked/leer/ohne Typ → 415; `Content-Length: 0` ohne Typ → 404 (richtig). AFFiNE, OpenCloud, Paperless tolerieren das.

**Lösung:** In der `HTTPRoute` bekommen Anfragen ohne `Content-Type` am Gateway `text/plain`; Anfragen mit `Content-Type` laufen unverändert (C.6, `d12143f`). Prüfung: chunked/leer/ohne Typ → 404, JSON leer chunked weiter 400 (Typ nicht überschrieben).

**Irrweg:** Erste Regel (`214670b`) entfernte `application/octet-stream` — der Header kommt gar nicht an. Ursache war ein Nachbau mit `curl --data-binary ''`, das stillschweigend `x-www-form-urlencoded` setzt; für Nachbauten ohne Typ `-H 'Content-Type:'` verwenden.

**Alternative (nicht umgesetzt):** eigene Ingress-Regel für `wiki.rm-it.org` in `cloudflared` mit `originRequest.disableChunkedEncoding: true`. Übernimmt die Länge nur aus dem `Content-Length`-Header (`proxy/proxy.go`) und startet die Tunnel-Pods aller Apps neu.

**Diagnose ohne Browser-Werkzeuge:** `kubectl exec -n kube-system <cilium-pod> -c cilium-agent -- hubble observe --last 4000 --protocol http --http-path '/api/…' -o json` zeigt Header am Gateway (Ringpuffer, läuft schnell über).

## Bewusst zurückgestellt

| Punkt | Risiko bis dahin |
|---|---|
| Single Sign-on (OIDC über Keycloak) | Kostet in Docmost eine Lizenz; zwei lokale Konten sind tragbar |
| Öffentliche Freigabelinks | Hinter Access nicht nutzbar; bräuchte eigene Bypass-Policy für den Freigabepfad |
| Eigener draw.io-Server (`DRAWIO_URL`) | draw.io-Editor lädt von `embed.diagrams.net`; Zeichnungen werden in Docmost gespeichert |
| Typesense-Suche, KI-Funktionen | PostgreSQL-Suche reicht für zwei Personen |
| Automatisierung mit Todoist (API) | Verbindung nur über Links |

## Rezept-Changelog

| Version | Datum | Änderung |
|---|---|---|
| 1.0 | 17.12.2026 | Erstfassung nach Ricos Entscheidungen (Docmost ersetzt AFFiNE; Off-site und Renovate-Regel mit der Implementierung) |
| 1.1 | 21.12.2026 | **Abweichung von Entscheidung 3 (Rico, 21.12.2026):** Start vor Abschluss von OpenCloud Block I. Prüfung 0.0 ergab Block I offen (I.3, I.3a, I.4); Rico entscheidet bewusst, Docmost trotzdem zu beginnen. OpenCloud ruht bis zum Abschluss von Docmost bzw. bis Rico umschaltet. |
| 1.2 | 21.12.2026 | **Greenfield (Rico, Entscheidung 11):** kein Umzug aus AFFiNE. 0.6 nur noch Größen; G.2, G.3, G.5 entfallen; Torbedingung 2 in Block H durch Bestätigung von Rico und Partner ersetzt; Schlussarchiv H.1 bleibt |
| 1.3 | 21.12.2026 | **Befunde Teil 0 (Rico bestätigt):** Extensions `unaccent` und `pg_trgm` in der `Database`-CR (B.1, Architekturentscheidung 1); Liveness-Probe auf `/api/health/live` statt `/api/health` (C.5); `DISABLE_LINK_PREVIEWS=true` (C.5); Voreinstellung der Suche heißt `database`, nicht `postgres` (Hintergrund); A.1 ohne Label `cnpg.io/reload` — keines der vier bestehenden Rollen-Secrets trägt es (Form von AFFiNE, wie in A.1 vorgesehen) |
| 1.4 | 21.12.2026 | C.5: Secret-Volume `docmost-offsite` gleich mit `defaultMode: 0440` statt `0400` (im Rezept bereits als Ausweg genannt; OpenCloud-Sidecar läuft so). C.3: `seccompProfile` bei Redis auf Pod-Ebene statt am Container. `__DOCMOST_TAG__` = `0.98.2`, `__DOCMOST_UID__` = `1000`, `__RCLONE_TAG__` = `1.76.0` eingesetzt |
| 1.5 | 21.12.2026 | D.2: Health-Prüfung aus dem Sidecar über `127.0.0.1` statt `localhost` (busybox löst `localhost` als `::1` auf, Docmost lauscht nur auf IPv4) |
| 1.6 | 21.12.2026 | Stolperstein 1: leere POSTs kommen über `cloudflared` chunked ohne `Content-Type` an, Fastify antwortet 415. C.6: `HTTPRoute` mit zwei Regeln (`text/plain` für Anfragen ohne Typ). Erste Regel (`octet-stream` entfernen) war wirkungslos und ist ersetzt |
| 1.7 | 21.12.2026 | E.4: Partner im Workspace `member`, im Space „Klarteo“ `admin` (Rico, gewollt); Test der Reset-Mail bewusst ausgelassen (Rico). G.1 begonnen: Space „Klarteo“ |
| 1.8 | 21.12.2026 | G.4 Live-Test zu zweit grün (Rico und Partner); gleichzeitiges Bearbeiten in der Datenbank belegt, übrige Punkte laut Rico. Block G ✅, H-Bedingung 3 erfüllt |
| 1.9 | 22.12.2026 | F.3: Nachtlauf, Restore-Probe und Barman grün, Block F ✅. Erwartung im Verify-Modus korrigiert: `archive/<Tag>/data` entsteht erst bei geänderten oder gelöschten Dateien |
| 1.10 | 30.12.2026 | Ergebnisprotokoll F: Restore-Probe wiederholt (grün), 8 Nachtläufe in Folge — Torbedingung 4 für Block H erfüllt. |
