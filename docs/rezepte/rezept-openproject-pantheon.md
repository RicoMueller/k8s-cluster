# Kochrezept: OpenProject auf Pantheon (Projektplanung für die Firma)

> OpenProject Community Edition als Projekt- und Aufgabenplanung für Rico und den Geschäftspartner (später ggf. Kunden) auf dem Pantheon-Cluster: Datenbank im Shared-Cluster `pantheon-pg`, Anhänge auf einem `qnap-iscsi`-PVC mit QNAP-Snapshots und nächtlichem Off-site-Backup (rclone crypt als Sidecar, Muster OpenCloud H.3 / Docmost C.4), Systemmails über `noreply@rm-it.org`, Cloudflare Access vor dem Login, Updates über Renovate-Pull-Requests. **Umfang: ein Nachmittag** (Teil 0 bis F.2); nur die Restore-Probe F.3 wartet auf den ersten Nachtlauf.

*Rezeptversion: 1.0 — Dezember 2026 · Cluster: Pantheon · Zielversion: OpenProject `__OPENPROJECT_TAG__` (Recherche 18.12.2026: neuestes Release `18.0.2` vom 09.12.2026, Image-Variante `18.0.2-slim`, in 0.1 bestätigen)*

> **Status:** Entwurf vom 18.12.2026, noch kein Block begonnen. Die Fakten zu OpenProject stammen aus der offiziellen Dokumentation (Systemanforderungen, Umgebungsvariablen, Docker, Helm-Chart, ausgehende Mails) und aus `values.yaml` und Templates des offiziellen Helm-Charts `opf/helm-charts`. Was dort widersprüchlich oder nicht eindeutig ist, prüft **Teil 0** gegen Image und Quellcode, bevor eine Datei entsteht. Werte, die erst Teil 0 ermittelt, stehen als `__NAME__` im Rezept.

> **Reihenfolge der Vorhaben (CLAUDE.md: sequenziell, Rico 18.12.2026).** Start erst **nach Docmost** (mindestens Docmost Teil 0 bis F abgeschlossen). Beim Start `CLAUDE.md` → „Laufendes Vorhaben" auf dieses Rezept umstellen (0.0).

---

## Inhalt

- **Zweck** · **Entscheidungen** · **Blockplan** · **Voraussetzungen** · **Hintergrund**
- **Architekturentscheidungen 1–6**
- **Repository-Struktur**
- **Teil 0** — Vorab-Checks, Version, Image, Variablen *(Claude Code)*
- **Block A** — Secrets *(Rico)*
- **Block B** — Datenbank *(Claude Code)*
- **Block C** — App-Manifeste, Off-site-Sidecar, Renovate *(Claude Code)*
- **Block D** — Rollout und interne Verifikation *(Claude Code)*
- **Block E** — Externer Zugang, Konten, Partner *(⏸ HALT, Rico)*
- **Block F** — Backup: Snapshots, Off-site, Restore-Probe *(1 HALT)*
- **Block G** — Homepage-Kachel und Abschluss *(Claude Code)*
- **Definition of Done** · **Bewusst zurückgestellt** · **Changelog**

---

## Zweck

Eine gemeinsame Projektplanung für die Firma. Ergebnis dieses Rezepts:

1. OpenProject läuft unter `https://projekte.rm-it.org`, abgesichert durch Cloudflare Access (E-Mail-OTP) **vor** dem OpenProject-Login.
2. Persönliche Konten für Rico (Administrator) und den Partner; Selbstregistrierung ist aus, das technische Konto `admin` ist gesperrt.
3. Die Datenbank `openproject` liegt in `pantheon-pg` und ist damit im WAL-Archiving und den Barman-Backups nach Hetzner.
4. Anhänge liegen auf einem PVC (10 Gi, erweiterbar), gesichert durch QNAP-Snapshots (täglich, 14 Tage) und ein nächtliches, verschlüsseltes Off-site-Backup auf die Hetzner Storage Box — **ab dem ersten Tag**.
5. OpenProject verschickt Systemmails (Einladungen, Benachrichtigungen, Passwort-Reset) als `Pantheon Projekte <noreply@rm-it.org>` über IONOS.
6. Image-Updates kommen als Renovate-Pull-Request mit eigener Regel — **ab dem ersten Tag**.

## Entscheidungen (Rico, 18.12.2026)

| # | Frage | Entscheidung |
|---|---|---|
| 1 | Zweck und Nutzer | Projektplanung für Rico und Partner (Firma); Kunden später möglich |
| 2 | Hostname | `projekte.rm-it.org` |
| 3 | Backup der Anhänge | QNAP-Snapshots **und** Off-site-Sidecar direkt mit der Implementierung |
| 4 | Zeitpunkt | Nach Docmost |
| 5 | Lizenz und Anmeldung *(Vorschlag, in 0.0 bestätigen)* | Community Edition (GPL-3.0), lokale Konten; eigene OIDC-Anbieter sind laut Doku ein Enterprise-Add-on |
| 6 | Zugangsschutz *(Vorschlag, in 0.0 bestätigen)* | Cloudflare Access (E-Mail-OTP) vor dem Login; Access-Application **vor** dem DNS-Eintrag, zuerst nur Ricos Adresse |
| 7 | Systemmails *(Vorschlag, in 0.0 bestätigen)* | IONOS-Postfach `noreply@rm-it.org` wiederverwenden |
| — | Später | Kundenzugang, Echtzeit-Textbearbeitung (Hocuspocus), Kalender-/Nextcloud-Integrationen |

## Blockplan

| Block | Inhalt | Rico aktiv | Claude Code | HALTs | Wirkung im Cluster |
|---|---|---|---|---|---|
| 0 | Rezept starten, Version, Image-Eigenschaften, Variablen im Quellcode, Cluster-Kapazität | ~5 Min | ~30 Min | 0 | keine |
| A | Secrets: Datenbank, App, SMTP, Off-site (Storage-Box-Sub-Account) | ~25 Min | Prüfung `ENC[` | — | keine |
| B | DatabaseRole und Database mit Extensions | Push freigeben | ~10 Min | 0 | Rolle + Datenbank live |
| C | Namespace, PVC, Deployment (web, worker, offsite), Service, Route, Renovate-Regel | Push freigeben | ~35 Min | 0 | keine (noch kein Schalter) |
| D | Flux-Kustomization `apps-openproject`, Rollout, Health-Checks | Push freigeben | ~20 Min | 0 | OpenProject läuft intern |
| E | Access-Application, DNS, Anmeldung, Konten, Partner, Mailtest | ~20 Min | Gegenproben | 1 | extern erreichbar |
| F | QNAP-Snapshots, Off-site-Erstlauf, Restore-Probe | ~5 Min | ~15 Min | 1 | Backup aktiv |
| G | Homepage-Kachel, Rezept und CLAUDE.md abschließen | Push freigeben | ~15 Min | 0 | Kachel sichtbar |

**Nachmittag-Ziel:** Teil 0 bis F.2 und G in einem Durchgang (≈ 3–3,5 h, davon Rico ≈ 1 h). F.3 (Restore-Probe nach dem ersten Nachtlauf) erledigt Claude Code zu Beginn der Folgesitzung. Projekte, Typen und Workflows einrichten ist Inhaltsarbeit und **nicht** Teil dieses Rezepts.

## Voraussetzungen

| Voraussetzung | Herkunft |
|---|---|
| Flux CD, SOPS/age, eine Flux-Kustomization je App | Repo-Konvention |
| StorageClass `qnap-iscsi` (`reclaimPolicy: Delete`, `allowVolumeExpansion: true`) | `infrastructure/controllers/storage/qnap-iscsi/` |
| `pantheon-pg` (PG 18, CNPG 1.30), Barman aktiv | `rezept-cnpg-backup-pantheon.md` |
| `pantheon-gateway` mit HTTP-Listener (Tunnel) und HTTPS-Listener (`*.rm-it.org`, LAN) | OpenCloud Block B |
| Tunnel `pantheon-apps`, One-time PIN als IdP in Cloudflare Access | Paperless Teil A |
| Postfach `noreply@rm-it.org`, SPF/DKIM/DMARC in der Cloudflare-Zone | AFFiNE Teil G |
| Hetzner Storage Box `u620152` mit freiem Sub-Account-Platz (belegt: `sub1` Paperless, `sub2` UrdaSot-Archiv, `sub3` OpenCloud, `sub4` Docmost) | OpenCloud H.2, Docmost A.3 |
| Lokal: `kubectl-cnpg`, `cloudflared`, `openssl`, `rclone`, `sops` | — |

**Offizielle Dokumentation:**
- [OpenProject — Systemanforderungen](https://www.openproject.org/docs/installation-and-operations/system-requirements/)
- [OpenProject — Umgebungsvariablen](https://www.openproject.org/docs/installation-and-operations/configuration/environment/)
- [OpenProject — Docker-Installation](https://www.openproject.org/docs/installation-and-operations/installation/docker/)
- [OpenProject — Helm-Chart](https://www.openproject.org/docs/installation-and-operations/installation/helm-chart/) und [Chart-Quellen `opf/helm-charts`](https://github.com/opf/helm-charts/tree/main/charts/openproject)
- [OpenProject — Ausgehende Mails](https://www.openproject.org/docs/installation-and-operations/configuration/outbound-emails/)
- [OpenProject — Anmeldung und Registrierung](https://www.openproject.org/docs/system-admin-guide/authentication/login-registration-settings/)
- [OpenProject — Releases](https://github.com/opf/openproject/releases)

---

## Hintergrund — was OpenProject braucht

| Komponente | Rolle in Pantheon |
|---|---|
| `docker.io/openproject/openproject:X.Y.Z-slim` | Rails-Anwendung ohne eingebaute Datenbank; das Helm-Chart verwendet ausschließlich `-slim`, weil das Vollimage (mit PostgreSQL) **nicht ohne root läuft**. Ein Image, mehrere Rollen über Startskripte in `/app/docker/prod/`: `migrate`, `seeder`, `web` (Puma, Port 8080), `worker` (GoodJob). |
| PostgreSQL | Datenbank `openproject`; unterstützt ab PostgreSQL 16 (Systemanforderungen), Helm-Chart bündelt selbst PG 18. **Pflicht-Extensions:** `pg_trgm`, `btree_gist`, `unaccent`. OpenProject legt zusätzlich eine ICU-Collation für Versionssortierung an (braucht `CREATE` im Schema `public` — hat der Datenbank-Eigentümer). |
| Cache | Helm-Chart: Memcached. Hier: Rails-`file_store` auf einem gemeinsamen `emptyDir` von web und worker (Architekturentscheidung 2). |
| Hocuspocus | Echtzeit-Textbearbeitung; laut Doku standardmäßig **aus** (`OPENPROJECT_REAL__TIME__TEXT__COLLABORATION__ENABLED=false`) → entfällt. |
| SMTP | `smtp.ionos.de:587` (STARTTLS), Absender `noreply@rm-it.org` |

| Pfad im Container | Inhalt | Storage in Pantheon |
|---|---|---|
| `/var/openproject/assets/files` | Anhänge an Arbeitspaketen, Wiki, Projekten; Exporte | PVC `openproject-assets` (`qnap-iscsi`, 10 Gi), eingehängt unter `/var/openproject/assets` |
| `/tmp`, `/app/tmp` | Uploads in Arbeit, Cache, Pid-Dateien | `emptyDir` (Root-Dateisystem schreibgeschützt) |
| — | Projekte, Arbeitspakete, Konten, Einstellungen, Wiki-Texte | Datenbank `openproject` in `pantheon-pg` |

> **Merksatz für das Backup:** Alles außer Dateianhängen steckt in der Datenbank (Barman, Hetzner Object Storage). Anhänge liegen auf dem PVC (QNAP-Snapshots + Off-site-Sidecar). Eine Wiederherstellung braucht **beides**, am besten vom selben Tag.

---

## Architekturentscheidung 1: Datenbank im Shared-Cluster `pantheon-pg`

> **Entscheidung:** Datenbank `openproject` und Rolle `openproject` deklarativ über CNPG-CRDs in `infrastructure/controllers/databases/pantheon-pg/`, die drei Extensions in der `Database`-CR (CNPG legt sie mit Superuser-Rechten an, wie `vector` bei AFFiNE).
>
> **Verworfen:** eingebettetes PostgreSQL des Vollimages bzw. des Helm-Charts — ungesichert, eigener Lebenszyklus, widerspricht der Pantheon-Datenbankstrategie.

## Architekturentscheidung 2: Eigene Manifeste statt Helm-Chart, ein Pod für web und worker

> **Problemstellung.** Das offizielle Helm-Chart verteilt web und worker auf zwei Deployments und verlangt für Anhänge ein **ReadWriteMany**-Volume. `qnap-iscsi` ist ReadWriteOnce, und Trident hängt ein iSCSI-Volume nicht in einen zweiten Pod ein (`already mounted`, OpenCloud F.2/H.3). Außerdem läuft das Seeding im Chart als `Job` — in Flux-Pfaden mit Renovate-erfassten Images verboten (CLAUDE.md: `Job.spec.template` ist unveränderlich).
>
> **Entscheidung:**
> 1. **Ein Deployment `openproject`, ein Pod** mit den Containern `web`, `worker` und `offsite` (Off-site-Sidecar), alle am selben PVC. `strategy: Recreate`, `replicas: 1`.
> 2. **Migration und Seeding als initContainer** (`migrate`, dann `seeder --skip-migrate`, wie die Chart-Reihenfolge). Beides ist idempotent (das Chart lässt den Seeder bei jedem Upgrade laufen); Folge: jeder Pod-Start dauert 1–3 Minuten länger.
> 3. **Cache als `file_store` auf einem gemeinsamen `emptyDir`** (`/app/tmp`, von web und worker eingehängt) statt Memcached: Da beide Prozesse im selben Pod laufen, sehen sie denselben Cache; ein Pod weniger, kein weiteres Image. Nach einem Neustart ist der Cache leer — unkritisch.
> 4. **Eigene Manifeste statt Helm-Release:** Pantheon kennt bisher nur zwei HelmReleases (cert-manager, CNPG) für Plattform-Controller; Apps sind durchweg schlichte Manifeste. Probes, Sicherheitskontext und Variablen werden aus dem Chart übernommen und in `UPSTREAM.md` mit der Chart-Version belegt.
>
> **Verworfen:** Helm-Chart mit NFS-Volume (RWX) — Anhänge lägen ohne Snapshot-Konzept auf einer NFS-Freigabe, und der Seeder-Job widerspricht der Job-Regel.

## Architekturentscheidung 3: Konfiguration über Umgebungsvariablen, Geheimnisse aus SOPS

> OpenProject liest Einstellungen aus `OPENPROJECT_*`-Variablen (Einstellungsname in Großbuchstaben, `_` im Namen wird zu `__`). **Per Variable gesetzte Einstellungen sind in der Administrationsoberfläche gesperrt** — gewollt für Selbstregistrierung und Mailversand.
>
> - **`DATABASE_URL` wird per `$(OP_DB_PASSWORD)` zusammengesetzt** — die Variable muss **vor** `DATABASE_URL` stehen (AFFiNE-Stolperstein 3), Passwort nur hex (AFFiNE-Stolperstein 1). Der Hilfsname beginnt bewusst **nicht** mit `OPENPROJECT_`, damit OpenProject ihn nicht als Einstellung deutet.
> - **`SECRET_KEY_BASE`** (`openssl rand -hex 64`, laut Docker-Doku über Neustarts konstant halten) und das Passwort des technischen Kontos `admin` kommen aus SOPS.
> - **`enableServiceLinks: false`** (Paperless-Lehre): Ein Service `openproject` würde sonst `OPENPROJECT_PORT=tcp://…` injizieren — bei OpenProject besonders heikel, weil das Präfix `OPENPROJECT_` als Einstellung gelesen wird.
> - **`OPENPROJECT_HTTPS=true`** und `OPENPROJECT_HOST__NAME=projekte.rm-it.org`. Weil Envoy am HTTP-Listener `X-Forwarded-Proto` mit `http` überschreibt, setzt die HTTPRoute den Header auf `https` (OpenCloud-Stolperstein 5, gleiches Muster wie `apps/pantheon/opencloud/httproutes.yaml`) — sonst Weiterleitungsschleife.

## Architekturentscheidung 4: Zugang — Access vor dem Login, Seed-Admin gezähmt, Registrierung zu

> **Problemstellung.** Eine frische Installation legt das Konto `admin` mit Passwort `admin` an (Passwortwechsel beim ersten Login erzwungen). Wer die Seite zuerst aufruft, kann es übernehmen — dasselbe Erster-Besucher-Risiko wie bei AFFiNE `/admin` und Docmost-Setup. Die Selbstregistrierung steht standardmäßig auf „manuelle Freischaltung" (Wert `2`).
>
> **Entscheidung:**
> 1. **Seed-Passwort aus SOPS** (`OPENPROJECT_SEED__ADMIN__USER__PASSWORD`, Passwortwechsel-Zwang aus): Das Standardpasswort existiert nie. Genaue Variablennamen prüft 0.4 (Doku und Chart schreiben sie unterschiedlich).
> 2. **Cloudflare Access (E-Mail-OTP) vor OpenProject**, Access-Application **vor** dem DNS-Eintrag (Paperless-Lehre 1.20). Policy zuerst nur Ricos Adresse, dann der Partner.
> 3. **Persönliche Konten statt `admin`:** Rico legt in E.3 ein eigenes Administratorkonto an und **sperrt** danach `admin`. Partner per Einladungsmail.
> 4. **Selbstregistrierung aus** per Variable (`OPENPROJECT_SELF__REGISTRATION=0`; Bedeutung der Werte prüft 0.4).
>
> **Konsequenz:** Kundenzugang später heißt: Adresse in die Access-Policy **und** Konto in OpenProject. Öffentliche Projekte sind hinter Access nicht öffentlich — gewollt.

## Architekturentscheidung 5: Backup in drei Schichten, Off-site als Sidecar

> **Entscheidung (Muster OpenCloud Architekturentscheidung 7 / H.3, Docmost Architekturentscheidung 4):**
>
> | Schicht | Was | Wiederherstellung |
> |---|---|---|
> | 1. QNAP-Snapshots (täglich, 14 Tage) | LUN von `openproject-assets` | Vollständig, LUN zurückrollen |
> | 2. Off-site, nächtlich, **rclone crypt** → Storage Box, Sub-Account `u620152-sub5`, als **Sidecar `offsite` im OpenProject-Pod** | `/var/openproject/assets`; geänderte/gelöschte Dateien 30 Tage im Archiv (`--backup-dir`) | Anhänge vollständig |
> | 3. Barman (bestehend) | DB `openproject` | PITR |
>
> - **Skripte aus Docmost übernehmen** (`apps/pantheon/docmost/backup/script.yaml`: `schalter`, `loop.sh`, `takt.sh`, `offsite.sh`), nur Namen und Kopfkommentar anpassen.
> - **Lauf um `00:17` UTC** (01:17 MEZ): vor Docmost (00:47 UTC), OpenCloud (01:17 UTC) und Paperless (02:00 UTC) — die Läufe teilen sich die zehn Verbindungen der Storage Box nicht.
> - **Eigener Sub-Account**, Ziel ein Unterverzeichnis (OpenCloud-Stolperstein 13).
> - **Bewusst akzeptiert:** crash-konsistent, RPO 24 h; Datenbank und Anhänge können bis zu einem Tag auseinanderliegen.
> - **Restart-Folge:** Ein rclone-Tag-Bump startet den Pod neu (inklusive Migration/Seeding, 1–3 Min). Unkritisch → normaler Pull Request, keine Dashboard-Freigabe.

## Architekturentscheidung 6: Renovate-Regel ab dem ersten Tag

> OpenProject veröffentlicht mehrere Linien parallel (z. B. 17.9.x und 18.0.x am selben Tag) und Tags in mehreren Formen (`18`, `18.0`, `18.0.2`, jeweils mit und ohne `-slim`). Deshalb:
> - Nur `X.Y.Z-slim` (Regex), nie schwebende Tags, kein Automerge.
> - **Migrationen laufen beim Pod-Start** (initContainer `migrate`) → vor Minor/Major Release-Notes lesen und On-Demand-Backup von `pantheon-pg` (wie Keycloak-Regel).
> - **Major-Updates nur nach Freigabe im Dependency Dashboard** (Majors haben in der Vergangenheit die PostgreSQL-Mindestversion angehoben, z. B. 16.0 auf PG 16).

---

## Repository-Struktur

```
clusters/pantheon/
└── apps-openproject.yaml                ← Flux-Kustomization (Schalter, erst Block D)

infrastructure/controllers/databases/pantheon-pg/
├── openproject-db-role-secret.yaml      ← SOPS (Namespace databases) — Rico, Block A
├── openproject-role.yaml                ← DatabaseRole
├── openproject-database.yaml            ← Database mit pg_trgm, btree_gist, unaccent
└── kustomization.yaml                   ← drei Einträge ergänzen

apps/pantheon/openproject/
├── kustomization.yaml
├── UPSTREAM.md                          ← Ergebnisse aus Teil 0 (Tag, Digest, UID, Variablen, Chart-Version)
├── namespace.yaml
├── openproject-secret.yaml              ← SOPS: db-password, secret-key-base, admin-password — Rico, Block A
├── openproject-smtp-secret.yaml         ← SOPS: smtp-password — Rico, Block A
├── pvc.yaml                             ← openproject-assets (qnap-iscsi, 10 Gi)
├── deployment.yaml                      ← initContainer migrate/seeder; web, worker, offsite
├── service.yaml
├── httproute.yaml
└── backup/
    ├── openproject-offsite-secret.yaml  ← SOPS: rclone.conf, id_ed25519 — Rico, Block A
    └── script.yaml                      ← ConfigMap openproject-offsite-script

renovate.json                            ← zwei packageRules openproject/openproject (Block C)
```

---

# Teil 0 — Vorab-Checks und Upstream-Abgleich *(Claude Code, ~30 Min)*

## 0.0 — Start

```bash
cd ~/k8s-cluster && git status -sb && git pull --rebase
grep -nE "^\| (D|E|F) " docs/rezepte/rezept-docmost-pantheon.md | head -3
# Erwartung: Docmost-Blöcke bis F mit ✅ — sonst STOPP (sequenzielle Vorhaben)
```

Rico bestätigt die als *Vorschlag* markierten Entscheidungen 5–7 (oder ändert sie). Claude Code stellt in `CLAUDE.md` → „Laufendes Vorhaben" auf dieses Rezept um (Docmost-Stand als einen Satz behalten) und committet: `docs(openproject): start openproject recipe`.

## 0.1 — Version und Tag

```bash
# 1. Neuestes stabiles Release und Release-Notes
curl -sI https://github.com/opf/openproject/releases/latest | grep -i '^location'
# Erwartung: .../releases/tag/v18.0.x oder neuer

# 2. Existiert der -slim-Tag, und zeigt der schwebende Tag auf dasselbe Image?
V=18.0.2     # aus Schritt 1, ohne führendes v
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:openproject/openproject:pull" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
for t in "${V%%.*}-slim" "$V-slim" "$V"; do
  printf "%-14s " "$t"
  curl -sI -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.oci.image.index.v1+json" \
    "https://registry-1.docker.io/v2/openproject/openproject/manifests/$t" | grep -iE '^(HTTP|docker-content-digest)' | tr '\n' ' '
  echo
done
# Erwartung: 18-slim und 18.0.2-slim mit demselben Digest, beide HTTP 200
```

→ `__OPENPROJECT_TAG__` = `X.Y.Z-slim`. In den Release-Notes seit 18.0.0 prüfen: PostgreSQL-Mindestversion (≤ 18), Hinweise zu Docker/Kubernetes, entfernte Variablen. Befunde in `UPSTREAM.md`.

## 0.2 — Image-Eigenschaften: Benutzer, Port, Startskripte

```bash
V=18.0.2-slim
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:openproject/openproject:pull" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
R=https://registry-1.docker.io/v2/openproject/openproject
M=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.oci.image.index.v1+json" "$R/manifests/$V" \
  | python3 -c 'import sys,json;d=json.load(sys.stdin);print([m["digest"] for m in d["manifests"] if m["platform"]["architecture"]=="amd64"][0])')
C=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.oci.image.manifest.v1+json" "$R/manifests/$M" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["config"]["digest"])')
curl -sL -H "Authorization: Bearer $TOKEN" "$R/blobs/$C" \
  | python3 -c 'import sys,json;c=json.load(sys.stdin)["config"];print({k:c.get(k) for k in ("User","ExposedPorts","Volumes","WorkingDir","Cmd","Entrypoint")})'
# Erwartung: User app bzw. 1000, ExposedPorts 8080/tcp, WorkingDir /app
```

> **Benutzer:** Das Helm-Chart setzt `runAsUser: 1000`, `fsGroup: 1000`. Steht im Image ein **Name** (`app`), muss die UID im Pod gesetzt werden (`runAsNonRoot` verlangt eine Zahl). Gegenprobe im Dockerfile des Tags (`https://raw.githubusercontent.com/opf/openproject/v18.0.2/docker/prod/Dockerfile`, Zeilen mit `useradd`/`USER`). → `__OPENPROJECT_UID__` (Erwartung `1000`).

## 0.3 — Helm-Chart als Referenz festhalten

```bash
C=https://raw.githubusercontent.com/opf/helm-charts/main/charts/openproject
curl -s "$C/Chart.yaml" | grep -E '^(version|appVersion):'
curl -s "$C/templates/web-deployment.yaml"    | grep -nE 'args|/app/docker|health_checks|Host|port' | head -20
curl -s "$C/templates/worker-deployment.yaml" | grep -nE 'args|/app/docker|status|7001' | head -20
curl -s "$C/templates/seeder-job.yaml"        | grep -nE 'args|/app/docker' | head
curl -s "$C/values.yaml" | grep -nE 'runAsUser|fsGroup|readOnlyRootFilesystem|tmpVolumes|mountPath|assets' | head -20
# Erwartung (Stand 18.12.2026): web /app/docker/prod/web, Probes /health_checks/default auf 8080 mit Header Host: localhost;
#   worker bash /app/docker/prod/worker, Probes /status/connected und /status auf 7001 (GOOD_JOB_PROBE_PORT);
#   seeder: migrate, dann seeder --skip-migrate; UID 1000, readOnlyRootFilesystem true, /tmp und /app/tmp beschreibbar
```

→ Chart-Version und die Befunde in `UPSTREAM.md`. Weicht etwas von C.4 ab, gilt das Chart; Abweichung ins Changelog.

## 0.4 — Variablen im Quellcode des Tags

```bash
V=18.0.2
B="https://raw.githubusercontent.com/opf/openproject/v$V"
curl -s "$B/config/constants/settings/definition.rb" \
  | grep -nE 'seed_admin_user|self_registration|host_name|https|default_language|rails_cache_store|attachments_storage_path|security_badge|mail_from|smtp_' | head -40
for s in web worker migrate seeder; do echo "== $s"; curl -s "$B/docker/prod/$s" | head -30; done
curl -s "$B/docker/prod/web" | grep -nE 'WORKERS|THREADS|PORT'
```

**Zu klären und in `UPSTREAM.md` festzuhalten:**

| Frage | Erwartung | Verwendung |
|---|---|---|
| Seed-Admin: Doku sagt `OPENPROJECT_SEED__ADMIN__USER__PASSWORD`, Chart `OPENPROJECT_SEED_ADMIN_USER_PASSWORD` — welche liest der Code? | Doppel-Unterstrich (Einstellung `seed_admin_user_password`) | C.4 |
| Gleiches für `…PASSWORD__RESET`, `…NAME`, `…MAIL` | dito | C.4 |
| `self_registration`: Bedeutung der Werte | `0` = aus, `1` = Aktivierung per Mail, `2` = manuell, `3` = automatisch | C.4 |
| `rails_cache_store`: zulässige Werte | `file_store` bzw. `:file_store`, Standard ohne Memcached | C.4 |
| Sprache für Seed-Daten | `OPENPROJECT_DEFAULT__LANGUAGE=de` reicht oder zusätzlich `OPENPROJECT_SEED_LOCALE` | C.4 |
| Versionsprüfung beim Hersteller abschaltbar | `OPENPROJECT_SECURITY__BADGE__DISPLAYED=false` | C.4 |
| Puma-Prozesse | Variable für Worker-Anzahl in `docker/prod/web` (z. B. `OPENPROJECT_WEB_WORKERS`) | C.4: für zwei Personen `1`, nur wenn die Variable existiert |
| `seeder` ohne `--skip-migrate` migriert selbst? | ja → Plan B: ein initContainer statt zwei | C.4 |

## 0.5 — Cluster-Zustand und Kapazität

```bash
kubectl get httproute -A --no-headers | wc -l
kubectl get gateway -n default pantheon-gateway -o jsonpath='{.status.listeners[*].attachedRoutes}{"\n"}'
# Erwartung: Routen = attachedRoutes je Listener (Cilium-Operator nicht eingefroren)
kubectl get ns openproject 2>&1 | tail -1                 # Erwartung: NotFound
kubectl cnpg psql pantheon-pg -n databases -- -tAc "SELECT 1 FROM pg_database WHERE datname='openproject';"
# Erwartung: leer
kubectl cnpg psql pantheon-pg -n databases -- -tAc \
  "SELECT name, default_version FROM pg_available_extensions WHERE name IN ('pg_trgm','btree_gist','unaccent') ORDER BY 1;"
# Erwartung: drei Zeilen (contrib im CNPG-Image)
kubectl top nodes
kubectl describe nodes | grep -A6 'Allocated resources' | grep -E 'memory|cpu'
# Erwartung: auf mindestens einem Worker >= 3 Gi Speicher frei (Pod-Requests ≈ 1,5 Gi, Limits ≈ 4,3 Gi)
```

### Ergebnisprotokoll Teil 0

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Release / `__OPENPROJECT_TAG__` | 18.0.x, `X.Y.Z-slim` | |
| Digest schwebend = fest | gleich | |
| PG-Mindestversion | ≤ 18 | |
| Benutzer / `__OPENPROJECT_UID__` | 1000 | |
| Port | 8080 | |
| Chart-Version, Probes, Startskripte | wie 0.3 | |
| Seed-Variablennamen | Doppel-Unterstrich | |
| `self_registration = 0` | aus | |
| Extensions verfügbar | 3 | |
| Gateway-Routen | gleich | |
| Freier Speicher auf einem Worker | ≥ 3 Gi | |

---

# Block A — Secrets *(Rico, ~25 Min, im eigenen Terminal)*

> Claude Code führt keinen dieser Befehle aus und liest keine Klartexte. Jeder Schritt ist ein eigener Block; Schritte mit Passwort-Eingabe stehen allein.

## A.1 — Datenbank- und App-Secret

```bash
cd ~/k8s-cluster
OP_DB_PW=$(openssl rand -hex 24)
OP_SECRET_KEY_BASE=$(openssl rand -hex 64)
OP_ADMIN_PW=$(openssl rand -hex 20)
D=infrastructure/controllers/databases/pantheon-pg
A=apps/pantheon/openproject
mkdir -p "$A/backup"
test -e "$D/openproject-db-role-secret.yaml" -o -e "$A/openproject-secret.yaml" && echo "STOPP: Datei existiert schon" || {
cat > "$D/openproject-db-role-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: openproject-db-role
  namespace: databases
  labels:
    cnpg.io/reload: "true"
type: kubernetes.io/basic-auth
stringData:
  username: openproject
  password: ${OP_DB_PW}
EOF
cat > "$A/openproject-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: openproject-secret
  namespace: openproject
type: Opaque
stringData:
  db-password: ${OP_DB_PW}
  secret-key-base: ${OP_SECRET_KEY_BASE}
  admin-password: ${OP_ADMIN_PW}
EOF
sops --encrypt --in-place "$D/openproject-db-role-secret.yaml"
sops --encrypt --in-place "$A/openproject-secret.yaml"
echo "OpenProject admin (technisch): $OP_ADMIN_PW"
}
grep -c 'ENC\[' "$D/openproject-db-role-secret.yaml" "$A/openproject-secret.yaml"
# Erwartung: je Datei >= 2
```

Das ausgegebene Passwort **jetzt** im Passwortmanager ablegen als **„OpenProject – admin (technisches Konto, wird in E.3 gesperrt)"**, danach:

```bash
unset OP_DB_PW OP_SECRET_KEY_BASE OP_ADMIN_PW
```

> Vor dem Schreiben mit `docmost-db-role-secret.yaml` vergleichen (`sops -d … | grep -v password`), ob Typ und Label übereinstimmen; bei Abweichung die Form von Docmost nehmen.

## A.2 — SMTP-Secret (Passwort aus Docmost übernehmen)

```bash
cd ~/k8s-cluster
A=apps/pantheon/openproject
SMTP_PW=$(sops -d --extract '["stringData"]["smtp-password"]' apps/pantheon/docmost/docmost-smtp-secret.yaml)
test -n "$SMTP_PW" && echo SMTP_PW_GELESEN || echo "STOPP: Schlüssel nicht gefunden"
```

> Liefert `--extract` nichts, liegt der Wert unter `data` (Base64): `sops -d --extract '["data"]["smtp-password"]' … | base64 -d`.

```bash
cat > "$A/openproject-smtp-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: openproject-smtp
  namespace: openproject
type: Opaque
stringData:
  smtp-password: ${SMTP_PW}
EOF
sops --encrypt --in-place "$A/openproject-smtp-secret.yaml"
unset SMTP_PW
grep -c 'ENC\[' "$A/openproject-smtp-secret.yaml"
# Erwartung: >= 1
```

> **Ein Postfach, ein Passwort:** Wird es bei IONOS geändert, müssen `affine-smtp` (falls noch vorhanden), `docmost-smtp`, `openproject-smtp` und die OpenCloud-/Keycloak-SMTP-Secrets gemeinsam erneuert werden.

## A.3 — Storage-Box-Sub-Account *(Weboberfläche)*

**Hetzner-Konsole → Storage Box `u620152` → Sub-Accounts → Sub-Account erstellen:** Basisverzeichnis `openproject-backup`, **SSH-Support an**, externe Erreichbarkeit an, Kommentar „Pantheon OpenProject Off-site". Erwartet wird `u620152-sub5` — abweichende Nummer notieren und in A.4/A.6 einsetzen. Passwort im Passwortmanager als **„Hetzner Storage Box – Sub-Account openproject-backup"**.

## A.4 — SSH-Schlüssel erzeugen und hinterlegen

```bash
ssh-keygen -t ed25519 -N "" -C "pantheon-openproject-offsite" -f ~/.ssh/id_ed25519_hetzner_openproject
```

Einzeln, fragt nach dem Sub-Account-Passwort aus A.3:

```bash
cat ~/.ssh/id_ed25519_hetzner_openproject.pub | ssh -p 23 u620152-sub5@u620152.your-storagebox.de install-ssh-key
```

```bash
ssh -p 23 -i ~/.ssh/id_ed25519_hetzner_openproject -o PasswordAuthentication=no u620152-sub5@u620152.your-storagebox.de ls
# Erwartung: Login OHNE Passwortabfrage
```

## A.5 — crypt-Passwörter erzeugen

```bash
OP_CRYPT1=$(openssl rand -hex 32); OP_CRYPT2=$(openssl rand -hex 32)
echo "OpenProject Off-site crypt password:  $OP_CRYPT1"
echo "OpenProject Off-site crypt password2: $OP_CRYPT2"
```

Beide **jetzt** im Passwortmanager ablegen als **„OpenProject Off-site – rclone crypt password"** und **„… password2"** (außerhalb von Pantheon). Ohne sie ist das Off-site-Backup nicht lesbar. Dieselbe Shell für A.6 offen lassen.

## A.6 — Off-site-Secret schreiben

```bash
cd ~/k8s-cluster
B=apps/pantheon/openproject/backup
P1=$(printf '%s' "$OP_CRYPT1" | rclone obscure -); P2=$(printf '%s' "$OP_CRYPT2" | rclone obscure -)
{
  cat <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: openproject-offsite
  namespace: openproject
type: Opaque
stringData:
  rclone.conf: |
    [storagebox]
    type = sftp
    host = u620152.your-storagebox.de
    user = u620152-sub5
    port = 23
    key_file = /work/id_ed25519
    shell_type = none
    md5sum_command = none
    sha1sum_command = none

    [offsite]
    type = crypt
    remote = storagebox:openproject
    password = ${P1}
    password2 = ${P2}
    filename_encoding = base64
  id_ed25519: |
EOF
  sed 's/^/    /' ~/.ssh/id_ed25519_hetzner_openproject
} > "$B/openproject-offsite-secret.yaml"
sops --encrypt --in-place "$B/openproject-offsite-secret.yaml"
unset OP_CRYPT1 OP_CRYPT2 P1 P2
grep -c 'ENC\[' "$B/openproject-offsite-secret.yaml"
# Erwartung: >= 2
```

> `remote = storagebox:openproject` — **nie die Wurzel des Sub-Accounts** (OpenCloud-Stolperstein 13). `filename_encoding = base64` von Anfang an (OpenCloud-Stolperstein 41).

**Fortsetzungssatz an Claude Code:** „Secrets für OpenProject liegen bereit, weiter mit Block B."

---

# Block B — Datenbank *(Claude Code; Push: Rico gibt frei)*

## B.1 — Prüfung und Manifeste

```bash
grep -c 'ENC\[' infrastructure/controllers/databases/pantheon-pg/openproject-db-role-secret.yaml \
  apps/pantheon/openproject/openproject-secret.yaml apps/pantheon/openproject/openproject-smtp-secret.yaml \
  apps/pantheon/openproject/backup/openproject-offsite-secret.yaml
grep -nE '^\s+(password|db-password|secret-key-base|admin-password|smtp-password|rclone\.conf|id_ed25519):' \
  infrastructure/controllers/databases/pantheon-pg/openproject-db-role-secret.yaml \
  apps/pantheon/openproject/*.yaml apps/pantheon/openproject/backup/*.yaml
# Erwartung: jede Wertzeile beginnt mit ENC[
```

`infrastructure/controllers/databases/pantheon-pg/openproject-role.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: DatabaseRole
metadata:
  name: openproject
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: openproject
  ensure: present
  login: true
  passwordSecret:
    name: openproject-db-role
```

`infrastructure/controllers/databases/pantheon-pg/openproject-database.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: openproject
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: openproject
  owner: openproject
  # Pflicht-Extensions laut OpenProject-Systemanforderungen. CNPG legt sie mit
  # Superuser-Rechten an -> der App-User braucht kein CREATE-EXTENSION-Recht.
  extensions:
    - name: pg_trgm
      ensure: present
    - name: btree_gist
      ensure: present
    - name: unaccent
      ensure: present
```

In `infrastructure/controllers/databases/pantheon-pg/kustomization.yaml` anhängen — **Secret und Rolle vor der Datenbank**:

```yaml
  - openproject-db-role-secret.yaml
  - openproject-role.yaml
  - openproject-database.yaml
```

## B.2 — Commit und Verifikation

```bash
kubectl kustomize infrastructure/controllers/databases/pantheon-pg/ > /dev/null && echo BUILD_OK
D=infrastructure/controllers/databases/pantheon-pg
git add "$D/openproject-db-role-secret.yaml" "$D/openproject-role.yaml" "$D/openproject-database.yaml" "$D/kustomization.yaml"
git commit -m "feat(openproject): add database role and database"
git show --stat HEAD                     # Rico zeigen, Freigabe abwarten
git pull --rebase && git push            # erst nach Freigabe
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-databases-cluster
kubectl wait databaserole/openproject -n databases --for=jsonpath='{.status.applied}'=true --timeout=180s
kubectl wait database/openproject -n databases --for=jsonpath='{.status.applied}'=true --timeout=180s
kubectl cnpg psql pantheon-pg -n databases -- -d openproject -tAc \
  "SELECT r.rolname, string_agg(e.extname, ',' ORDER BY e.extname) FROM pg_database d JOIN pg_roles r ON r.oid = d.datdba, pg_extension e WHERE d.datname='openproject' GROUP BY 1;"
# Erwartung: openproject|btree_gist,pg_trgm,plpgsql,unaccent
```

> Kurzzeitig `secrets "openproject-db-role" is forbidden` ist der bekannte RBAC-Wettlauf (AFFiNE A.3) — selbstheilend, die `wait`-Befehle decken ihn ab.

---

# Block C — App-Manifeste *(Claude Code; Push: Rico gibt frei)*

> Wirkt erst mit Block D (`clusters/pantheon/apps-openproject.yaml`). Platzhalter aus `UPSTREAM.md` einsetzen.

## C.1 — `UPSTREAM.md` und Namespace

`apps/pantheon/openproject/UPSTREAM.md`: Ergebnisprotokoll Teil 0 (Tag, Digest, UID, Chart-Version als Referenz, Variablennamen, Startskripte) — ohne Geheimnisse.

`namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: openproject
  labels:
    # OpenProject (-slim) läuft als UID __OPENPROJECT_UID__ mit schreibgeschütztem Root-Dateisystem
    # (Helm-Chart ist laut Doku restricted-konform), rclone ohne Privilegien.
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/warn: restricted
```

## C.2 — PVC

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: openproject-assets
  namespace: openproject
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: qnap-iscsi
  resources:
    requests:
      storage: 10Gi      # Anhänge; erweiterbar (allowVolumeExpansion: true)
```

## C.3 — Off-site-Skript

`backup/script.yaml`: ConfigMap `openproject-offsite-script` als Kopie von `apps/pantheon/docmost/backup/script.yaml` (Docmost C.4). Änderungen nur: Name/Namespace, Kopfkommentar „Rezept OpenProject Architekturentscheidung 5 / C.3". Pfade bleiben (`/data` im Sidecar). `schalter: an`.

## C.4 — Deployment

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: openproject
  namespace: openproject
spec:
  replicas: 1
  strategy:
    type: Recreate            # RWO-iSCSI-Volume: nie zwei Pods gleichzeitig
  selector:
    matchLabels:
      app: openproject
  template:
    metadata:
      labels:
        app: openproject
      annotations:
        # Anheben, wenn loop.sh geändert wird (Schalter, takt.sh, offsite.sh wirken ohne Neustart)
        pantheon.rm-it.org/config-revision: "1"
    spec:
      enableServiceLinks: false   # sonst OPENPROJECT_PORT=tcp://… -> wird als Einstellung gelesen
      terminationGracePeriodSeconds: 90   # Chart: shutdownTimeout 60 + 30 für laufende Jobs
      securityContext:
        runAsNonRoot: true
        runAsUser: __OPENPROJECT_UID__
        runAsGroup: __OPENPROJECT_UID__
        fsGroup: __OPENPROJECT_UID__
        seccompProfile:
          type: RuntimeDefault
      # Migration und Seeding als initContainer statt Helm-Job (CLAUDE.md: keine Jobs mit
      # Renovate-Images). Beide idempotent; Reihenfolge wie im Helm-Chart (Teil 0.3).
      initContainers:
        - name: migrate
          # renovate: datasource=docker depName=docker.io/openproject/openproject
          image: docker.io/openproject/openproject:__OPENPROJECT_TAG__
          imagePullPolicy: IfNotPresent
          args: ["bash", "/app/docker/prod/migrate"]
          envFrom:
            - configMapRef: { name: openproject-env }
          env: &secretEnv
            # Reihenfolge wichtig: $(OP_DB_PASSWORD) wird nur expandiert,
            # wenn die Variable VOR DATABASE_URL steht (AFFiNE-Stolperstein 3).
            - name: OP_DB_PASSWORD
              valueFrom:
                secretKeyRef: { name: openproject-secret, key: db-password }
            - name: DATABASE_URL
              value: postgres://openproject:$(OP_DB_PASSWORD)@pantheon-pg-rw.databases.svc.cluster.local:5432/openproject
            - name: SECRET_KEY_BASE
              valueFrom:
                secretKeyRef: { name: openproject-secret, key: secret-key-base }
            - name: OPENPROJECT_SEED__ADMIN__USER__PASSWORD     # Name aus 0.4
              valueFrom:
                secretKeyRef: { name: openproject-secret, key: admin-password }
            - name: OPENPROJECT_SMTP__PASSWORD
              valueFrom:
                secretKeyRef: { name: openproject-smtp, key: smtp-password }
          securityContext: &csc
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          volumeMounts: &opMounts
            - { name: assets, mountPath: /var/openproject/assets }
            - { name: tmp, mountPath: /tmp }
            - { name: app-tmp, mountPath: /app/tmp }
          resources: &initRes
            requests: { memory: 512Mi, cpu: 100m }
            limits: { memory: 1Gi }
        - name: seeder
          # renovate: datasource=docker depName=docker.io/openproject/openproject
          image: docker.io/openproject/openproject:__OPENPROJECT_TAG__
          imagePullPolicy: IfNotPresent
          args: ["bash", "/app/docker/prod/seeder", "--skip-migrate"]
          envFrom:
            - configMapRef: { name: openproject-env }
          env: *secretEnv
          securityContext: *csc
          volumeMounts: *opMounts
          resources: *initRes
      containers:
        - name: web
          # renovate: datasource=docker depName=docker.io/openproject/openproject
          image: docker.io/openproject/openproject:__OPENPROJECT_TAG__
          imagePullPolicy: IfNotPresent
          args: ["/app/docker/prod/web"]
          ports:
            - containerPort: 8080
          envFrom:
            - configMapRef: { name: openproject-env }
          env: *secretEnv
          securityContext: *csc
          volumeMounts: *opMounts
          # Probes wie im Helm-Chart: Host-Header nötig, weil die Prüfung die Pod-IP trifft
          # und Rails fremde Hostnamen ablehnt.
          startupProbe:
            httpGet: { path: /health_checks/default, port: 8080, httpHeaders: [{ name: Host, value: localhost }] }
            periodSeconds: 15
            timeoutSeconds: 5
            failureThreshold: 20      # bis 5 Minuten
          readinessProbe:
            httpGet: { path: /health_checks/default, port: 8080, httpHeaders: [{ name: Host, value: localhost }] }
            periodSeconds: 10
            timeoutSeconds: 5
          livenessProbe:
            httpGet: { path: /health_checks/default, port: 8080, httpHeaders: [{ name: Host, value: localhost }] }
            periodSeconds: 15
            timeoutSeconds: 5
            failureThreshold: 3
          resources:
            requests: { memory: 768Mi, cpu: 200m }
            limits: { memory: 2Gi }
        - name: worker
          # renovate: datasource=docker depName=docker.io/openproject/openproject
          image: docker.io/openproject/openproject:__OPENPROJECT_TAG__
          imagePullPolicy: IfNotPresent
          args: ["bash", "/app/docker/prod/worker"]
          envFrom:
            - configMapRef: { name: openproject-env }
          env:
            - name: GOOD_JOB_PROBE_PORT
              value: "7001"
            # danach dieselben Secret-Variablen wie oben (YAML-Anker lassen sich nicht
            # erweitern -> beim Schreiben ausformulieren, Reihenfolge beibehalten)
          securityContext: *csc
          volumeMounts: *opMounts
          livenessProbe:
            httpGet: { path: /status/connected, port: 7001 }
            periodSeconds: 30
            failureThreshold: 5
          readinessProbe:
            httpGet: { path: /status, port: 7001 }
            periodSeconds: 30
          resources:
            requests: { memory: 512Mi, cpu: 100m }
            limits: { memory: 1536Mi }
        # Off-site-Backup (Architekturentscheidung 5): Trident hängt das iSCSI-Volume nicht in einen
        # zweiten Pod ein, daher Sidecar. Lauf dauert Minuten; ein Tag-Bump ist unkritisch.
        - name: offsite
          # renovate: datasource=docker depName=docker.io/rclone/rclone
          image: docker.io/rclone/rclone:1.76.0
          imagePullPolicy: IfNotPresent
          command: ["/bin/sh", "/script/loop.sh"]
          env:
            - name: RUN_AT
              value: "00:17"             # UTC = 01:17 MEZ, vor Docmost (00:47), OpenCloud (01:17), Paperless (02:00)
          securityContext: *csc
          volumeMounts:
            - { name: assets, mountPath: /data, readOnly: true }
            - { name: offsite-secret, mountPath: /secret, readOnly: true }
            - { name: offsite-script, mountPath: /script, readOnly: true }
            - { name: offsite-work, mountPath: /work }
          resources:
            requests: { memory: 64Mi, cpu: 25m }
            limits: { memory: 256Mi }
      volumes:
        - name: assets
          persistentVolumeClaim:
            claimName: openproject-assets
        - name: tmp
          emptyDir: {}
        - name: app-tmp                  # gemeinsamer file_store-Cache von web und worker
          emptyDir: { sizeLimit: 2Gi }
        - name: offsite-secret
          secret:
            secretName: openproject-offsite
            defaultMode: 0400
        - name: offsite-script
          configMap:
            name: openproject-offsite-script
        - name: offsite-work
          emptyDir: {}
```

> **YAML-Anker** (`&secretEnv`, `&csc`, `&opMounts`) hier nur zur Kürze des Rezepts. In der Datei **ausformulieren**: Kustomize löst Anker zwar auf, aber Renovate und `git diff` werden unübersichtlich, und der Worker braucht die Secret-Variablen zusätzlich zu `GOOD_JOB_PROBE_PORT`. Prüfung nach dem Schreiben: `kubectl kustomize … | grep -c 'name: DATABASE_URL'` → `4` (migrate, seeder, web, worker).
>
> Die rclone-Version muss mit OpenCloud und Docmost übereinstimmen (`grep -rn 'rclone/rclone:' apps/pantheon/`); weicht sie inzwischen ab, die dort aktuelle nehmen.

Nicht geheime Einstellungen als ConfigMap `openproject-env` in derselben Datei (vor dem Deployment) — Namen nach 0.4 abgleichen:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: openproject-env
  namespace: openproject
data:
  OPENPROJECT_HOST__NAME: projekte.rm-it.org
  OPENPROJECT_HTTPS: "true"
  OPENPROJECT_HSTS: "false"                  # HSTS setzt Cloudflare; im LAN kein Zwang
  OPENPROJECT_DEFAULT__LANGUAGE: de
  OPENPROJECT_ATTACHMENTS__STORAGE__PATH: /var/openproject/assets/files
  OPENPROJECT_RAILS__CACHE__STORE: file_store   # Architekturentscheidung 2 (kein Memcached)
  OPENPROJECT_SELF__REGISTRATION: "0"        # aus (Bedeutung in 0.4 bestätigt)
  OPENPROJECT_SECURITY__BADGE__DISPLAYED: "false"   # keine Versionsabfrage beim Hersteller
  OPENPROJECT_SEED__ADMIN__USER__PASSWORD__RESET: "false"   # Passwort ist stark und im Passwortmanager
  OPENPROJECT_SEED__ADMIN__USER__MAIL: noreply@rm-it.org
  POSTGRES_STATEMENT_TIMEOUT: 120s           # Chart-Standard
  TMPDIR: /tmp
  # Systemmails über IONOS (wie AFFiNE ADR 5): 587 = STARTTLS
  OPENPROJECT_EMAIL__DELIVERY__METHOD: smtp
  OPENPROJECT_SMTP__ADDRESS: smtp.ionos.de
  OPENPROJECT_SMTP__PORT: "587"
  OPENPROJECT_SMTP__DOMAIN: rm-it.org
  OPENPROJECT_SMTP__AUTHENTICATION: login
  OPENPROJECT_SMTP__USER__NAME: noreply@rm-it.org
  OPENPROJECT_SMTP__ENABLE__STARTTLS__AUTO: "true"
  OPENPROJECT_MAIL__FROM: "Pantheon Projekte <noreply@rm-it.org>"
  # Nur wenn 0.4 die Variable bestätigt: ein Puma-Prozess reicht für zwei Personen.
  # OPENPROJECT_WEB_WORKERS: "1"
```

> Die ConfigMap steht **nicht** per `subPath` im Pod, wirkt aber über `envFrom` erst nach einem Neustart: bei Änderungen `pantheon.rm-it.org/config-revision` anheben (CLAUDE.md, nie `kubectl rollout restart`).

## C.5 — Service, HTTPRoute, Kustomization

`service.yaml`: Service `openproject`, Port 80 → `targetPort: 8080`, Selektor `app: openproject`.

`httproute.yaml`:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: openproject
  namespace: openproject
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
  hostnames:
    - projekte.rm-it.org
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /
      filters:
        - type: RequestHeaderModifier   # Tunnel -> HTTP-Listener: Envoy überschreibt X-Forwarded-Proto mit http
          requestHeaderModifier:        # -> mit OPENPROJECT_HTTPS=true Weiterleitungsschleife (OpenCloud-Stolperstein 5).
            set:                        # Außen erzwingt Cloudflare HTTPS, am HTTPS-Listener ohnehin https.
              - name: X-Forwarded-Proto
                value: https
      backendRefs:
        - name: openproject
          port: 80
```

`kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - namespace.yaml
  - openproject-secret.yaml
  - openproject-smtp-secret.yaml
  - backup/openproject-offsite-secret.yaml
  - backup/script.yaml
  - pvc.yaml
  - deployment.yaml
  - service.yaml
  - httproute.yaml
```

## C.6 — Renovate-Regeln

In `renovate.json` → `packageRules`, nach der Docmost-Regel:

```json
    {
      "description": "OpenProject: nur X.Y.Z-slim (das Vollimage enthaelt PostgreSQL und laeuft nicht ohne root; schwebende Tags wie 18-slim nie). Migration und Seeding laufen als initContainer beim Pod-Start -> vor Minor-Updates Release-Notes lesen und On-Demand-Backup von pantheon-pg (Rezept OpenProject, Architekturentscheidung 6). Kein Automerge.",
      "matchPackageNames": ["docker.io/openproject/openproject"],
      "allowedVersions": "/^\\d+\\.\\d+\\.\\d+-slim$/"
    },
    {
      "description": "OpenProject-Major (z. B. 18 -> 19) nur nach Freigabe im Dependency Dashboard: Majors koennen die PostgreSQL-Mindestversion anheben und grosse Migrationen enthalten.",
      "matchPackageNames": ["docker.io/openproject/openproject"],
      "matchUpdateTypes": ["major"],
      "dependencyDashboardApproval": true
    },
```

```bash
python3 -m json.tool renovate.json > /dev/null && echo JSON_OK
```

> Renovate behandelt `-slim` als Kompatibilitäts-Suffix und schlägt nur Tags mit demselben Suffix vor; die Regex sichert das zusätzlich ab. Die vier `image:`-Zeilen im Deployment (migrate, seeder, web, worker) landen in **einem** Pull Request, weil sie dieselbe Version tragen.

## C.7 — Build-Check und Commit

```bash
kubectl kustomize apps/pantheon/openproject/ > /dev/null && echo BUILD_OK
kubectl kustomize apps/pantheon/openproject/ | grep -c 'name: DATABASE_URL'        # Erwartung: 4
grep -n "__OPENPROJECT_TAG__\|__OPENPROJECT_UID__" -r apps/pantheon/openproject/ || echo KEINE_PLATZHALTER
git add apps/pantheon/openproject/ renovate.json
git status -s apps/pantheon/openproject/            # nur erwartete Dateien
git commit -m "feat(openproject): add app manifests, offsite sidecar and renovate"
git show --stat HEAD                                # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
```

> Die Variablennamen von OpenProject enthalten selbst doppelte Unterstriche — deshalb sucht die zweite Prüfung gezielt nach den beiden Rezept-Platzhaltern. `git add apps/pantheon/openproject/` ist zulässig, weil das Verzeichnis ausschließlich Dateien dieses Schritts enthält — vorher mit `git status -s` bestätigen.

---

# Block D — Rollout und interne Verifikation *(Claude Code; Push: Rico gibt frei)*

## D.1 — Flux-Kustomization

`clusters/pantheon/apps-openproject.yaml`: Kopie von `apps-paperless.yaml` mit `name: apps-openproject` und `path: ./apps/pantheon/openproject` (`interval: 10m`, `prune: true`, `wait: false`, `decryption: sops/sops-age`).

```bash
git add clusters/pantheon/apps-openproject.yaml
git commit -m "feat(openproject): enable flux kustomization"
git show --stat HEAD                            # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization apps-openproject
```

## D.2 — initContainer, Pods, Health

```bash
kubectl rollout status deploy/openproject -n openproject --timeout=900s
# Erster Start: Image-Pull (~1 GB) + Migration des leeren Schemas + Seeding -> bis 15 Minuten
kubectl get pod -n openproject -l app=openproject        # Erwartung: 3/3 Running
kubectl logs -n openproject deploy/openproject -c migrate --tail=20 | grep -iE "migrat|error" | tail -5
kubectl logs -n openproject deploy/openproject -c seeder  --tail=40 | grep -iE "seed|admin|error" | tail -8
# Erwartung: Migrationen ausgeführt, Seeding fertig, keine Fehler
kubectl logs -n openproject deploy/openproject -c web    --tail=30 | grep -iE "puma|listening|error"
kubectl logs -n openproject deploy/openproject -c worker --tail=30 | grep -iE "good_?job|error"
# Health über den Sidecar (gleicher Pod, busybox-wget im rclone-Image), Host-Header wie bei den Probes
kubectl exec -n openproject deploy/openproject -c offsite -- \
  wget -qO- --header 'Host: localhost' http://localhost:8080/health_checks/all; echo
# Erwartung: alle Prüfungen "PASSED" (database, mail, puma, worker …)
kubectl exec -n openproject deploy/openproject -c offsite -- \
  wget -S -O /dev/null --header 'Host: projekte.rm-it.org' --header 'X-Forwarded-Proto: https' \
  http://openproject.openproject.svc.cluster.local/login 2>&1 | grep -E 'HTTP/'
# Erwartung: HTTP/1.1 200 (kein 301 auf https -> Proxy-Header wird erkannt)
kubectl cnpg psql pantheon-pg -n databases -- -d openproject -tAc \
  "SELECT login, admin, status FROM users WHERE login='admin';"
# Erwartung: admin|t|1 (aktiv)
kubectl cnpg psql pantheon-pg -n databases -- -d openproject -tAc \
  "SELECT name, value FROM settings WHERE name IN ('self_registration','host_name');"
# Hinweis: per Variable gesetzte Werte stehen ggf. nicht in der Tabelle -> E.5 prüft in der Oberfläche
kubectl logs -n openproject deploy/openproject -c offsite --tail=5 | grep -v 'host key'
# Erwartung: "== Lauf beginnt …" und "== Lauf fertig …" (fast leeres Verzeichnis, Sekunden)
```

> **Signaturen:** `Permission denied @ dir_s_mkdir … /var/openproject/assets` → UID/`fsGroup` (Teil 0.2). `Read-only file system` auf einem Pfad außerhalb `/tmp`/`/app/tmp` → Pfad als weiteres `emptyDir` ergänzen (Befund ins Changelog). `PG::InsufficientPrivilege … extension` → Extension fehlt in der `Database`-CR. `password authentication failed` → Reihenfolge der Variablen oder Secrets weichen ab. `Blocked hosts` / HTTP 403 in den Probes → Host-Header. `OOMKilled` → Limits anheben (Rico entscheidet). Jeweils anhalten, Befund nennen, Vorschlag machen.

---

# Block E — Externer Zugang, Konten, Partner *(⏸ HALT, Rico, ~20 Min)*

> **⏸ HALT [Rico]**
>
> **E.1 — Access-Application** *(Cloudflare Zero Trust → Access → Applications → Add → Self-hosted)*: Name `OpenProject`, Domain `projekte.rm-it.org`, Session 24 h, Identity Provider One-time PIN. Policy `openproject-allow` (Action **Allow**, Include **Emails**: nur Ricos Adresse) **der Application zuordnen** und speichern (AFFiNE-Stolperstein 11).
>
> **E.2 — DNS-Route:**
> ```bash
> cloudflared tunnel route dns pantheon-apps projekte.rm-it.org
> ```
>
> **E.3 — Anmeldung und eigenes Konto:** `https://projekte.rm-it.org` → OTP → OpenProject-Login als `admin` mit dem Passwort aus A.1.
> 1. *Administration → Benutzer → Neuer Benutzer*: eigenes Konto (Login `rico`, Ricos Adresse, **Administrator** an), Passwort setzen und im Passwortmanager als **„OpenProject – Rico"** ablegen.
> 2. Abmelden, als `rico` anmelden, *Administration → Benutzer → admin → Sperren*.
> 3. *Administration → Authentifizierung*: Selbstregistrierung zeigt „deaktiviert" und ist gesperrt (per Variable gesetzt).
>
> **E.4 — Partner:** Access-Policy `openproject-allow` um die Adresse des Partners ergänzen; in OpenProject *Administration → Benutzer → Einladen* (Rolle: Administrator oder normales Mitglied mit Projektrollen — Rico entscheidet). Partner nimmt die Einladungsmail an und setzt sein Passwort.
>
> **Fortsetzungssatz:** „OpenProject-Konten stehen, admin gesperrt, Partner eingeladen, weiter mit E.5."

## E.5 — Gegenproben *[Claude Code]*

```bash
curl -sI https://projekte.rm-it.org/ | grep -iE '^(HTTP|location)'
# Erwartung: HTTP/2 302 auf …cloudflareaccess.com (ohne Anmeldung kein Zugriff)
kubectl cnpg psql pantheon-pg -n databases -- -d openproject -tAc \
  "SELECT login, admin, status FROM users WHERE type='User' ORDER BY id;"
# Erwartung: admin|t|3 (gesperrt), rico|t|1, Partner|…|4 (eingeladen) -> nach Annahme 1
kubectl logs -n openproject deploy/openproject -c worker --since=30m | grep -iE "mail|smtp|deliver" | tail -5
# Erwartung: Versand der Einladung ohne Fehler (Mails verschickt der worker)
```

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Access vor OpenProject | 302 auf Access | |
| Keine Weiterleitungsschleife nach Anmeldung | Startseite lädt | |
| `admin` gesperrt | Status 3 | |
| Selbstregistrierung | aus, nicht änderbar | |
| Einladungsmail angekommen | ja, Absender `Pantheon Projekte <noreply@rm-it.org>` | |
| Partner angemeldet | ja | |
| Anhang hochladen (Testprojekt, Arbeitspaket mit Bild) | Bild wird angezeigt | |

---

# Block F — Backup *(1 HALT)*

## F.1 — Bestandsaufnahme *[Claude Code]*

```bash
pv=$(kubectl get pvc -n openproject openproject-assets -o jsonpath='{.spec.volumeName}')
echo "openproject-assets $pv $(kubectl get pv "$pv" -o jsonpath='{.spec.csi.volumeAttributes.internalName}')"
kubectl exec -n openproject deploy/openproject -c offsite -- find /data -type f | head -5
# Erwartung: mindestens die Testdatei aus E.5 unter /data/files/…
```

## F.2 — ⏸ HALT: Snapshots *(Rico, ~5 Min)*

> **⏸ HALT [Rico]**
> **QNAP → Speicher & Snapshots** → LUN aus F.1: Snapshot-Zeitplan **täglich, 14 Tage**.
>
> **Fortsetzungssatz:** „Snapshots eingerichtet, weiter mit F.3."

## F.3 — Off-site-Lauf und Restore-Probe *[Claude Code]*

Nach dem nächsten Nachtlauf (00:17 UTC), zu Beginn der Folgesitzung:

```bash
kubectl logs -n openproject deploy/openproject -c offsite --tail=10 | grep -v 'host key'
# Erwartung: "== Lauf fertig …" nach 00:17 UTC des Folgetags
kubectl exec -n openproject deploy/openproject -c offsite -- env MODE=verify sh /script/offsite.sh 2>&1 | grep -v 'host key'
# Erwartung: "letzter Erfolg: <heute>", Ordner archive/data, RESTORE_DATA_OK
kubectl get backup -n databases --sort-by=.metadata.creationTimestamp | tail -2
# Erwartung: Base-Backup nach dem Anlegen der Datenbank (enthält openproject)
```

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| LUN-Name | — | |
| QNAP-Snapshot-Zeitplan | täglich, 14 Tage | |
| Erstlauf / Nachtlauf | „Lauf fertig" | |
| `last-success` bei Hetzner | vorhanden | |
| Restore-Probe | `RESTORE_DATA_OK` | |
| Barman: Base-Backup nach B.2 | ja | |

## F.4 — Wiederherstellungs-Stufen (beschrieben)

| Szenario | Weg |
|---|---|
| Arbeitspaket/Anhang versehentlich gelöscht | Arbeitspakete: kein Papierkorb → Barman-PITR in einen **Test-Cluster** und gezielt zurückholen; Anhang: `offsite:archive/<Tag>/data` oder QNAP-Snapshot klonen |
| PVC/LUN defekt, QNAP lebt | QNAP-Snapshot zurückrollen (OpenProject vorher auf 0 skalieren — per Commit `replicas: 0`) |
| QNAP verloren | Neue Instanz nach diesem Rezept **mit demselben `SECRET_KEY_BASE`**, DB per Barman-PITR auf den Zeitpunkt des letzten `last-success`, `offsite:data` nach `/var/openproject/assets` zurückspielen (gleiche crypt-Passwörter, `filename_encoding = base64`) |

---

# Block G — Homepage-Kachel und Abschluss *(Claude Code; Push: Rico gibt frei)*

## G.1 — Homepage-Kachel

In `apps/pantheon/homepage/configmap.yaml` eine Kachel „OpenProject" nach dem Muster der bestehenden App-Kacheln: `href: https://projekte.rm-it.org/`, Beschreibung „Projekte und Aufgaben". **Ohne `siteMonitor`**: Die Health-Checks verlangen den Host-Header `localhost`, den Homepage nicht setzen kann; ein Fehlalarm wäre schlimmer als keine Anzeige. `pantheon.rm-it.org/config-revision` in `apps/pantheon/homepage/deployment.yaml` anheben.

```bash
kubectl kustomize apps/pantheon/homepage/ > /dev/null && echo BUILD_OK
git add apps/pantheon/homepage/configmap.yaml apps/pantheon/homepage/deployment.yaml
git commit -m "feat(homepage): add openproject tile"
git show --stat HEAD                     # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl rollout status deploy/homepage -n homepage --timeout=180s
```

## G.2 — Dokumentation

- Dieses Rezept: Blockplan ✅ + Datum, Ergebnisprotokolle ausgefüllt, Abweichungen ins Changelog.
- `CLAUDE.md`: „Laufendes Vorhaben" zurück auf das nächste Vorhaben; OpenProject als abgeschlossen eintragen (offen: F.3 bzw. erster Renovate-Pull-Request).
- Commit `docs(openproject): complete openproject recipe`.

---

## Definition of Done

- [ ] `https://projekte.rm-it.org` hinter Access; Konten `rico` (Admin) und Partner; `admin` gesperrt; Selbstregistrierung aus
- [ ] Systemmails (Einladung, Benachrichtigung, Passwort-Reset) kommen an
- [ ] Datenbank `openproject` mit drei Extensions in `pantheon-pg`, im Barman-Backup
- [ ] `/health_checks/all` vollständig grün; Pod 3/3 Running
- [ ] QNAP-Snapshots täglich/14 Tage; Off-site-Nachtlauf und Restore-Probe grün
- [ ] Renovate-Regeln aktiv; erster OpenProject-Pull-Request nach Release-Notes-Prüfung gemergt
- [ ] Homepage-Kachel vorhanden

## Bewusst zurückgestellt

| Punkt | Risiko bis dahin |
|---|---|
| Single Sign-on (OIDC über Keycloak) | Eigene OIDC-Anbieter sind laut Doku ein Enterprise-Add-on; zwei lokale Konten sind tragbar |
| Kundenzugang | Je Kunde Access-Policy und Konto; erst bei Bedarf, eigene Entscheidung (ggf. Access-Gruppe) |
| Echtzeit-Textbearbeitung (Hocuspocus) | Gleichzeitiges Bearbeiten derselben Beschreibung führt zu Konfliktmeldung statt Zusammenführung |
| Memcached | `file_store` im Pod reicht für einen Pod; bei mehreren Replikas nötig |
| Eingehende Mails (Antwort auf Benachrichtigung erzeugt Kommentar) | Antworten auf Benachrichtigungen landen im `noreply`-Postfach |
| Integrationen (OpenCloud/Nextcloud-Dateiablage, Kalender, GitHub/GitLab) | Verknüpfung nur über Links |
| Metriken (`OPENPROJECT_METRICS_ENABLED`) in Prometheus | Keine App-Metriken, nur Pod-Ressourcen |

## Rezept-Changelog

| Version | Datum | Änderung |
|---|---|---|
| 1.0 | 18.12.2026 | Erstfassung nach Ricos Entscheidungen (Firma, `projekte.rm-it.org`, Off-site mit der Implementierung, nach Docmost) |
