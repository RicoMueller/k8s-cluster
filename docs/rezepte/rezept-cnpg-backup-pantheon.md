# Kochrezept: Off-site-Backup für `pantheon-pg` (CNPG Barman Cloud Plugin → Hetzner Object Storage)

> Eigenständiges Rezept für das **Off-site-Backup der CloudNativePG-Datenbank** `pantheon-pg` auf dem Pantheon-Cluster — kontinuierliches WAL-Archiving plus geplante Base-Backups nach Hetzner Object Storage (S3), mit verifiziertem Restore-Test.
>
> Dieses Dokument ist **unabhängig** von der Pantheon-Hauptanleitung und vollständig in sich abgeschlossen.

*Rezeptversion: 1.3 — Dezember 2026 · Cluster: Pantheon*

---

## Inhalt

- **Zweck** · **Voraussetzungen** · **Hintergrund**
- **Architekturentscheidung 1** — Barman Cloud *Plugin* statt In-Tree `barmanObjectStore`
- **Architekturentscheidung 2** — Hetzner *Object Storage* (S3) statt *Storage Box* (SFTP)
- **Architekturentscheidung 3** — Backup-Aufteilung nach Datenart (DB vs. Dokumente)
- **Repository-Struktur**
- **Teil A — Voraussetzung: cert-manager**
- **Teil B — Voraussetzung: Barman Cloud Plugin** (inkl. B.7 Re-Vendor-Ablauf bei Plugin-Updates)
- **Teil C — Hetzner Object Storage bereitstellen**
- **Teil D — Secret + ObjectStore + Cluster-Aktivierung**
- **Teil E — Erstes Backup & Verifikation**
- **Teil F — Restore-Test** (der eigentliche Kern)
- **Definition of Done** · **Offene Punkte** · **Storage-Vorfall** · **Stolperstein: Renovate-Tag-Bump vs. gevendortes Manifest** · **Rezept-Changelog**
---

## Zweck

Ein produktionsnahes, **wiederherstellbar bewiesenes** Off-site-Backup der gemeinsam genutzten PostgreSQL-Instanz `pantheon-pg` aufbauen. Das Rezept deckt ab:

1. **Kontinuierliches WAL-Archiving** — jede Transaktion wird laufend nach Hetzner archiviert (Point-in-Time-Recovery-Fähigkeit).
2. **Geplante Base-Backups** — regelmäßige vollständige Sicherungspunkte via `ScheduledBackup`.
3. **S3-natives Ziel** — Hetzner Object Storage, EU-Rechenzentrum (FSN1), DSGVO-konform.
4. **Verifizierter Restore** — Nachweis, dass aus dem Backup eine byte-identische Datenbank rekonstruierbar ist. Ein Backup ohne getesteten Restore ist kein Backup.
> **Warum das *vor* Paperless kommt.** Die Backup-Foundation muss stehen, *bevor* der erste stateful Workload mit echten Daten (Paperless-ngx) in den Cluster migriert. Backup nach der Datenmigration einzuführen ließe ein Fenster offen, in dem die Daten nur im Cluster liegen. Reihenfolge: erst sichern, dann Daten reinmigrieren.

## Voraussetzungen

| Voraussetzung | Herkunft |
|---------------|----------|
| Cluster läuft, `kubectl`-Zugriff vorhanden | Phase 3 |
| CloudNativePG-Operator ≥ 1.26 in `cnpg-system` (Pantheon: Einrichtung auf 1.30.0, Stand Dezember 2026: 1.30.2) | Phase 4 |
| `pantheon-pg`-Cluster läuft (PostgreSQL 18 via ImageCatalog) | — |
| Flux CD bootstrapped, SOPS mit Pantheon-Age-Key konfiguriert | Phase 4 |
| Homebrew (macOS) für `kubectl-cnpg`-Plugin | — |
| Hetzner-Account (kostenpflichtiges Object-Storage-Produkt) | — |

**Offizielle Dokumentation:**
- [Barman Cloud Plugin — Installation](https://cloudnative-pg.io/plugin-barman-cloud/docs/next/installation/)
- [Barman Cloud Plugin — Usage](https://cloudnative-pg.io/plugin-barman-cloud/docs/next/usage/)
- [CloudNativePG — kubectl Plugin](https://cloudnative-pg.io/documentation/current/kubectl-plugin/)
- [cert-manager](https://cert-manager.io/)
- [Hetzner Object Storage](https://docs.hetzner.com/storage/object-storage/)
---

## Hintergrund — was das Backup braucht

| Komponente | Rolle in Pantheon |
|------------|-------------------|
| cert-manager | Signiert die TLS-Zertifikate für die Sidecar-Kommunikation des Plugins. **Harte Voraussetzung** des Barman-Plugins. |
| Barman Cloud Plugin | Läuft als Deployment `barman-cloud` in `cnpg-system` + als Sidecar neben jeder Postgres-Instanz. Erledigt WAL-Archiving, Base-Backups, Restore. |
| `ObjectStore` (CRD) | Beschreibt das S3-Ziel (Bucket, Endpunkt, Credentials-Referenz). Eigene Ressource, referenziert vom Cluster über `.spec.plugins`. |
| SOPS-Secret | Trägt die Hetzner-S3-Credentials (`ACCESS_KEY_ID`, `ACCESS_SECRET_KEY`), verschlüsselt im Repo. |
| `ScheduledBackup` | Löst geplante Base-Backups aus (`method: plugin`). |

---

## Architekturentscheidung 1: Barman Cloud *Plugin* statt In-Tree `barmanObjectStore`

> **Problemstellung.** CloudNativePG bietet zwei Wege, nach S3 zu sichern: den eingebauten `.spec.backup.barmanObjectStore`-Block (In-Tree) und das separate **Barman Cloud Plugin** (eigene `ObjectStore`-CRD, referenziert über `.spec.plugins`).
>
> **Entscheidung: Plugin.** Der In-Tree-Weg ist seit CNPG 1.26 deprecated und wurde in **CNPG 1.30 entfernt**. Während der Einrichtung hob Renovate den Operator tatsächlich von 1.29.1 auf 1.30.0 — hätte hier der In-Tree-Weg gestanden, wäre er beim Upgrade kaputtgegangen. Der Plugin-Weg ist der einzige zukunftssichere für eine Neueinrichtung.
>
> **Verworfene Alternative — In-Tree `barmanObjectStore`.** Funktioniert auf 1.29 noch, aber jede Neueinrichtung darauf müsste beim nächsten Minor-Upgrade migrieren. Bewusst abgelehnt.
>
> **Konsequenz für GitOps-Ordering.** Operator (Plugin) und CR (`ObjectStore`) werden in **getrennte Flux-Kustomizations** mit `dependsOn` gesplittet, um CRD-Ordering-Races zu vermeiden — dasselbe Muster wie bei anderen CRD-basierten Controllern in Pantheon.

## Architekturentscheidung 2: Hetzner *Object Storage* (S3) statt *Storage Box* (SFTP)

> **Problemstellung.** Ursprünglich war die Hetzner **Storage Box** (BX21) als Backup-Ziel geplant, per SFTP/rsync/BorgBackup.
>
> **Entscheidung: Object Storage.** Barman Cloud schreibt ausschließlich in **Object Stores** (S3, Azure Blob, GCS) — nicht nach SFTP. Die Storage Box bietet *kein* S3. Hetzner **Object Storage** ist S3-nativ und damit das direkte, dokumentierte Ziel für das Plugin. Kein rclone-Sidecar, keine selbstgebaute S3-nach-SFTP-Brücke im kritischen Backup-Pfad.
>
> **Verworfene Alternative 1 — rclone-S3-Brücke zur Storage Box.** Ein `rclone serve s3`-Dienst als Übersetzer S3→SFTP wäre eine zusätzliche dauerhaft laufende, undokumentierte Komponente im Backup-Pfad — genau dort fragil, wo man es am wenigsten will (Restore im Ernstfall). `rclone serve s3` ist zudem als experimentell einzuordnen. Bewusst abgelehnt.
>
> **Verworfene Alternative 2 — MinIO-on-QNAP vorziehen.** Ein eigenes S3-Backend on-site (QNAP) würde das *Off-site*-Ziel der 3-2-1-Strategie verfehlen. MinIO bleibt für andere Zwecke (Terraform-State) vorgesehen, nicht als DB-Backup-Ziel.
>
> **Kosten.** Object Storage Basispreis ~5,99 €/mo netto inkl. 1 TB Storage + 1 TB Egress. Eingehender Traffic und S3-API-Calls sind unbegrenzt inklusive — stündliche Backups treiben die Kosten bei ~8 MB DB-Größe **nicht**. Effektiv nur der Basispreis.

## Architekturentscheidung 3: Backup-Aufteilung nach Datenart

> **Problemstellung.** Paperless-ngx (kommender Workload) hält zwei sehr verschiedene Datenarten: Metadaten/Index in PostgreSQL und die **Dokument-Dateien (PDFs/Scans) im PVC**. Ein DB-Backup allein sichert die Dokumente *nicht*.
>
> **Entscheidung: zwei getrennte Ziele nach Datenart.**
>
> | Datenart | Werkzeug | Ziel |
> |----------|----------|------|
> | Postgres-DB (Metadaten, Index) | CNPG Barman Cloud Plugin (S3) | Hetzner **Object Storage** |
> | Dokument-Dateien (PVC) | Datei-Sync (rsync/Borg/Restic CronJob) | Hetzner **Storage Box** BX21 |
>
> Deshalb wurde die Storage Box **nicht gekündigt** — sie bekommt den Doc-Sync-Zweck, der erst mit der Paperless-Migration relevant wird. Dieses Rezept deckt **nur den DB-Teil** ab.

---

## Repository-Struktur

```
infrastructure/controllers/
├── cert-manager/
│   ├── namespace.yaml
│   ├── helmrepository.yaml
│   ├── helmrelease.yaml
│   └── kustomization.yaml
├── barman-plugin/
│   ├── plugin-barman-cloud.yaml     # gevendortes Release-Manifest (Renovate-annotiert)
│   └── kustomization.yaml
└── databases/pantheon-pg/
    ├── cluster.yaml                 # + plugins-Block (WAL-Archiver)
    ├── backup-secret.yaml           # SOPS-verschlüsselt (S3-Credentials)
    ├── objectstore.yaml
    ├── scheduledbackup.yaml         # method: plugin
    └── kustomization.yaml

clusters/pantheon/
├── infrastructure-cert-manager.yaml     # wait: true
└── infrastructure-barman-plugin.yaml    # dependsOn: cert-manager, wait: true
```

---

## Teil A — Voraussetzung: cert-manager

Das Barman-Plugin braucht cert-manager für die Zertifikate der Sidecar-Kommunikation. Prüfen, ob vorhanden:

```bash
kubectl get pods -A | grep -i cert-manager
```

Falls **nichts** kommt (war in Pantheon der Fall — cert-manager fehlte komplett), GitOps-konform via HelmRelease deployen. `helm-controller` läuft bereits.

**A.1 — Verzeichnis + Manifeste** (`infrastructure/controllers/cert-manager/`):

`namespace.yaml`, `helmrepository.yaml` (Jetstack), `helmrelease.yaml` (Version gepinnt, CRDs aktiviert), `kustomization.yaml`. Kern des HelmRelease:

```yaml
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: cert-manager
  namespace: cert-manager
spec:
  interval: 1h
  chart:
    spec:
      chart: cert-manager
      version: "v1.20.3"
      sourceRef:
        kind: HelmRepository
        name: jetstack
        namespace: flux-system
      interval: 12h
  install:
    crds: CreateReplace
  upgrade:
    crds: CreateReplace
  values:
    crds:
      enabled: true
      keep: true
```

> **Renovate & HelmRelease.** Der flux-Manager von Renovate ist zwar standardmäßig aktiv, sein Dateimuster trifft aber nur `gotk-components.yaml`, und die steht in Pantheons `ignorePaths`. Erst der Block `flux.managerFilePatterns` in `renovate.json` (seit 09.12.2026) lässt ihn die `HelmRelease`-Versionen (cert-manager, cloudnative-pg) erfassen. Eine Inline-`# renovate:`-Annotation ist dann nicht nötig: die gepinnte `version:` plus die referenzierte `HelmRepository` genügen, auch wenn diese in einer eigenen Datei liegt. (Anders als bei Container-Images, wo `# renovate: datasource=docker` verwendet wird.) Bis dahin hatte Renovate keine HelmRelease erfasst (Log-Befund 09.12.2026: aktive Manager nur `github-actions`, `helm-values`, `kubernetes`, `regex`).

**A.2 — Flux-Einbindung** `clusters/pantheon/infrastructure-cert-manager.yaml` mit `wait: true` (cert-manager besteht aus Deployments, die Flux gesund prüfen kann — wichtig, damit abhängige Komponenten die Bereitschaft erkennen).

**A.3 — Verifizieren:**

```bash
flux get helmrelease -n cert-manager           # READY=True
kubectl get pods -n cert-manager               # 3 Pods Running
kubectl get crds | grep cert-manager           # certificates, issuers, clusterissuers, ...
```

---

## Teil B — Voraussetzung: Barman Cloud Plugin

**B.1 — Voraussetzungen prüfen:**

```bash
kubectl get deployment -n cnpg-system cloudnative-pg \
  -o jsonpath="{.spec.template.spec.containers[*].image}{'\n'}"   # ≥ 1.26
kubectl get pods -n cert-manager                                  # läuft
```

**B.2 — Manifest vendoren** (GitOps-konform, statt imperativem `kubectl apply`; Version anpassen — Erstinstallation war v0.12.0, Stand Dezember 2026 ist **v0.16.0**):

```bash
mkdir -p infrastructure/controllers/barman-plugin
curl -sL https://github.com/cloudnative-pg/plugin-barman-cloud/releases/download/v0.16.0/manifest.yaml \
  -o infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml
```

Prüfen, dass der Namespace durchgängig `cnpg-system` ist (Plugin **muss** im selben Namespace wie der Operator laufen — häufigste Fehlerquelle):

```bash
grep -E "^kind:|namespace: cnpg-system|image:" \
  infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml
```

**B.3 — Renovate-Annotation** an die Image-Zeile (gevendortes Roh-Manifest → `datasource=docker`):

```yaml
        image: ghcr.io/cloudnative-pg/plugin-barman-cloud:v0.16.0  # renovate: datasource=docker depName=ghcr.io/cloudnative-pg/plugin-barman-cloud
```

> **⚠️ Vendoring-Grenze — ein Renovate-PR ist hier nie mergebar.** Renovate ersetzt ausschließlich diese eine Tag-Zeile. Das Manifest trägt aber **zwei** versionsgebundene Artefakte: das Controller-Image (diese Zeile) und das **Sidecar-Image**, das Base64-kodiert in einem kustomize-generierten **Secret** (`plugin-barman-cloud-<hash>`, Schlüssel `SIDECAR_IMAGE`) liegt und per `secretKeyRef` ins Deployment gelangt. Dazu CRDs, RBAC und Labels. Ein Tag-Bump hebt den Controller an und lässt das Sidecar — den Teil, der WAL-Archiving und Backups tatsächlich ausführt — auf der alten Version. Am 08.09.2026 real gemessen (siehe Stolperstein am Ende). **Jeder Plugin-Update-PR wird nach B.7 behandelt, nicht gemergt.**

> **Das Manifest enthält ein unverschlüsseltes `kind: Secret`.** Es trägt nur den öffentlichen Namen des Sidecar-Images, keine Zugangsdaten, und darf **nicht** mit SOPS verschlüsselt werden (`infrastructure-barman-plugin` hat keine `decryption`). Weil CLAUDE.md Regel 2 Claude Code das Ändern von Dateien mit `kind: Secret` verbietet, braucht jeder Re-Vendor durch Claude Code Ricos ausdrückliche Ausnahme (so am 17.12.2026). Bis 1.2 stand hier fälschlich „ConfigMap“/`configMapKeyRef`; schon das v0.15.0-Manifest nutzte ein Secret.

**B.4 — Kustomization** (`kustomization.yaml` mit `resources: [plugin-barman-cloud.yaml]`).

**B.5 — Flux-Einbindung** `clusters/pantheon/infrastructure-barman-plugin.yaml` mit `dependsOn: infrastructure-cert-manager` und `wait: true`. Das `dependsOn` erzwingt die Reihenfolge — das Plugin startet erst, wenn cert-manager bereit ist.

**B.6 — Verifizieren:**

```bash
kubectl get kustomization -n flux-system infrastructure-barman-plugin   # READY=True
kubectl get pods -n cnpg-system                                          # barman-cloud-... Running 1/1
kubectl get crd objectstores.barmancloud.cnpg.io                         # vorhanden
```

**B.7 — Plugin-Update: Re-Vendor-Ablauf** (verifiziert 08.09.2026, v0.13.0-Körper → v0.15.0; erneut 17.12.2026, v0.15.0 → v0.16.0)

Ein Renovate-PR für dieses Manifest ist ein **Hinweis**, dass ein neues Release existiert — nicht das Update selbst. Ablauf:

```bash
# 1. Upstream-Manifest holen und gegen den Bestand diffen (Annotation herausfiltern)
V=v0.16.0
curl -sL https://github.com/cloudnative-pg/plugin-barman-cloud/releases/download/$V/manifest.yaml -o /tmp/barman-$V.yaml
wc -l /tmp/barman-$V.yaml                                   # mehrere hundert Zeilen, kein HTML
diff <(sed 's/ *# renovate:.*//' infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml) /tmp/barman-$V.yaml \
  | grep -E '^[<>]' | grep -v 'plugin-barman-cloud:v0\.'
#   Erwartung: Änderungen jenseits der Image-Zeile — typisch Secret-Hash + SIDECAR_IMAGE,
#   CRD-Beschreibungen, ggf. RBAC/Labels. Release-Notes (GitHub-API) auf Breaking Changes lesen.
#   17.12.2026 (v0.16.0): 55 Zeilen, nur Secret-Hash, SIDECAR_IMAGE und additive CRD-Felder.

# 2. Ersetzen und Annotation wieder anbringen (macOS-sed)
#    Datei enthält kind: Secret → Claude Code nur mit Ricos ausdrücklicher Ausnahme (Hinweis B.3)
cp /tmp/barman-$V.yaml infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml
sed -i '' "s|\(image: ghcr.io/cloudnative-pg/plugin-barman-cloud:$V\)\$|\1  # renovate: datasource=docker depName=ghcr.io/cloudnative-pg/plugin-barman-cloud|" \
  infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml
grep -c "renovate:" infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml   # = 1
kubectl kustomize infrastructure/controllers/barman-plugin/ > /dev/null && echo BUILD_OK

# 3. Commit, Push (nach Ricos Freigabe), Rollout
#    Gibt es einen Renovate-Pull-Request, im Body „supersedes #Nummer“ ergänzen
git add infrastructure/controllers/barman-plugin/plugin-barman-cloud.yaml
git commit -m "chore(barman-plugin): re-vendor manifest -> $V"
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source && flux reconcile kustomization infrastructure-barman-plugin
```

**Rollout begleiten.** Das neue Sidecar-Image ändert die Pod-Spec der Postgres-Instanzen → CNPG rollt instanzweise: erst die Replica, dann die Primary. Weil `cluster.yaml` keine `primaryUpdateMethod` setzt, gilt der Standard `restart`: Die Primary wird **an Ort und Stelle neu gestartet, ohne Switchover** (17.12.2026: Primary `pantheon-pg-2` blieb Primary, Promotion-Zeit unverändert; ganzer Rollout knapp 3 Minuten, Primary kurz `1/2`). Einmalige Abfragen statt Watch:

```bash
kubectl cnpg status pantheon-pg -n databases | grep -E "Primary instance|Status|Ready instances"
kubectl get pods -n databases -l cnpg.io/cluster=pantheon-pg \
  -o jsonpath='{range .items[*]}{.metadata.name}{": "}{range .spec.initContainers[*]}{.image}{" "}{end}{"\n"}{end}'
```

Erfolgskriterium ist **nicht** das Controller-Image, sondern: beide Pods zeigen `plugin-barman-cloud-sidecar:$V` — das Sidecar liegt in `initContainers` (natives Kubernetes-Sidecar mit `restartPolicy: Always`), **nicht** in `containers`. Bleibt der Restart aus (Sidecar-Tag unverändert, Pods mit altem `AGE`): `kubectl cnpg restart pantheon-pg -n databases` (rolling; verändert den Cluster → **Rico**).

Danach Teil E wiederholen (WAL-Archiving `OK`, On-Demand-Backup `completed`) und den Renovate-PR mit Verweis auf den Commit **schließen**, nicht mergen.

---

## Teil C — Hetzner Object Storage bereitstellen

Kostenpflichtiges Produkt, muss in der Hetzner Console selbst bestellt werden.

1. **Bucket erstellen** — Standort FSN1 (Falkenstein), Name z.B. `pantheon-cnpg-backup` (nur Kleinbuchstaben/Ziffern/Bindestriche, global eindeutig), Sichtbarkeit **Privat**.
2. **S3-Credentials generieren** — Access Key + Secret Key. Der Secret Key wird **nur einmal** angezeigt → sofort in den Passwortmanager.
3. **Endpunkt notieren** — Form `https://fsn1.your-objectstorage.com` (genaue Schreibweise aus der Console).
> **Kein SFTP-Drama.** Object Storage nutzt S3-Auth (Key/Secret), kein SSH — die „Äußere Erreichbarkeit"-/Key-Format-Probleme der Storage Box entfallen hier vollständig.

---

## Teil D — Secret + ObjectStore + Cluster-Aktivierung

Ablage in `infrastructure/controllers/databases/pantheon-pg/` (neben dem bestehenden Cluster-Manifest).

**D.1 — SOPS-Secret** `backup-secret.yaml`:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: pantheon-pg-backup-s3
  namespace: databases
type: Opaque
stringData:
  ACCESS_KEY_ID: "..."       # Hetzner Access Key
  ACCESS_SECRET_KEY: "..."   # Hetzner Secret Key
```

Verschlüsseln und **vor dem Commit** verifizieren:

```bash
sops --encrypt --in-place backup-secret.yaml
grep -E "ACCESS_KEY_ID|ENC\[|sops:" backup-secret.yaml   # Werte müssen ENC[...] sein
```

**D.2 — ObjectStore** `objectstore.yaml`:

```yaml
apiVersion: barmancloud.cnpg.io/v1
kind: ObjectStore
metadata:
  name: pantheon-pg-store
  namespace: databases
spec:
  configuration:
    destinationPath: s3://pantheon-cnpg-backup/
    endpointURL: https://fsn1.your-objectstorage.com
    s3Credentials:
      accessKeyId:
        name: pantheon-pg-backup-s3
        key: ACCESS_KEY_ID
      secretAccessKey:
        name: pantheon-pg-backup-s3
        key: ACCESS_SECRET_KEY
    wal:
      compression: gzip
    data:
      compression: gzip
```

> **`serverName` leer lassen.** Im ObjectStore bleibt `serverName` bewusst ungesetzt (nur für API-Kompatibilität vorhanden). Der Server-Name wird beim Restore im `externalClusters.plugin` gesetzt, nicht hier.

**D.3 — Cluster-Aktivierung** — `plugins:`-Block in `cluster.yaml` (auf `spec:`-Ebene):

```yaml
  plugins:
    - name: barman-cloud.cloudnative-pg.io
      isWALArchiver: true
      parameters:
        barmanObjectName: pantheon-pg-store
```

**D.4 — ScheduledBackup** auf Plugin-Methode umstellen (`scheduledbackup.yaml`):

```yaml
spec:
  schedule: "0 2 * * *"
  backupOwnerReference: self
  cluster:
    name: pantheon-pg
  method: plugin
  pluginConfiguration:
    name: barman-cloud.cloudnative-pg.io
```

**D.5 — Kustomization erweitern** (`backup-secret.yaml`, `objectstore.yaml` in `resources` aufnehmen), validieren, committen, reconcilen.

> **Rollout-Hinweis.** Der `plugins:`-Block löst einen Rolling-Update aus (Sidecar-Injection → Pods `2/2`). CNPG rollt vorsichtig: erst Replica, dann Primary via Switchover. Wenn eine Instanz *nicht* gesund ist, verweigert der Operator den Rollout (Schutzverhalten) — dann erst den Cluster heilen (siehe „Offene Punkte / Storage-Vorfall").

---

## Teil E — Erstes Backup & Verifikation

`kubectl-cnpg`-Plugin installieren (macOS):

```bash
brew install kubectl-cnpg
```

WAL-Archiving-Status prüfen:

```bash
kubectl cnpg status pantheon-pg -n databases | grep -A6 "Continuous Backup"
# Erwartung: Working WAL archiving: OK
```

Sidecar-Version in den Instanzen prüfen (muss zum Controller-Image passen, siehe B.3/B.7):

```bash
kubectl get pods -n databases -l cnpg.io/cluster=pantheon-pg \
  -o jsonpath='{range .items[*]}{.metadata.name}{": "}{range .spec.initContainers[*]}{.image}{" "}{end}{"\n"}{end}'
# Erwartung: ...plugin-barman-cloud-sidecar:v0.16.0 in beiden Pods
```

Base-Backup auslösen (legt ein `Backup`-Objekt an, verändert also den Cluster → **Rico**):

```bash
kubectl cnpg backup pantheon-pg -n databases \
  --method plugin --plugin-name barman-cloud.cloudnative-pg.io
```

Ergebnis prüfen (einmalige Abfrage, nach 1–2 Minuten wiederholen; 17.12.2026: 26 s):

```bash
kubectl get backup -n databases --sort-by=.metadata.creationTimestamp | tail -3   # jüngstes: completed
kubectl cnpg status pantheon-pg -n databases | grep -A7 "Continuous Backup"     # Last Successful Backup = eben
```

---

## Teil F — Restore-Test (der eigentliche Kern)

> **Prinzip.** Der Restore läuft in einen **separaten Test-Namespace** in einen **eigenen Cluster** — der produktive `pantheon-pg` wird nie angefasst. Bewusst **imperativ** (nicht GitOps), weil es Wegwerf-Infrastruktur ist, die *nicht* dauerhaft reconciled werden soll.
>
> **Teil F führt Rico aus.** F.1–F.4 und F.6 legen Objekte an oder löschen sie (`create`, `apply`, `delete`), F.1 liest zudem ein Secret (`get secret`). Das alles ist Claude Code nach CLAUDE.md Regel 1 und 2 verwehrt. Claude Code bereitet die Blöcke vor und prüft lesend nach (`kubectl cnpg status`, `kubectl get pods`).

**F.1 — Test-Namespace + Abhängigkeiten kopieren:**

```bash
kubectl create namespace restore-test

# S3-Secret kopieren
kubectl get secret pantheon-pg-backup-s3 -n databases -o yaml | \
  sed 's/namespace: databases/namespace: restore-test/' | kubectl apply -n restore-test -f -

# ImageCatalog kopieren (namespace-gebunden!)
kubectl get imagecatalog postgresql -n databases -o yaml | \
  sed 's/namespace: databases/namespace: restore-test/' | kubectl apply -n restore-test -f -
```

**F.2 — ObjectStore** im Test-Namespace (identisch zu D.2, aber `namespace: restore-test`).

**F.3 — Restore-Cluster:**

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: pantheon-pg-restore
  namespace: restore-test
spec:
  instances: 1
  imageCatalogRef:
    apiGroup: postgresql.cnpg.io
    kind: ImageCatalog
    name: postgresql
    major: 18
  storage:
    size: 10Gi
    storageClass: qnap-iscsi
  bootstrap:
    recovery:
      source: pantheon-pg-source
  externalClusters:
    - name: pantheon-pg-source
      plugin:
        name: barman-cloud.cloudnative-pg.io
        parameters:
          barmanObjectName: pantheon-pg-store
          serverName: pantheon-pg      # Name des QUELL-Servers
```

> **Bewusst kein `plugins:`-Block** im Restore-Cluster — er soll nur *lesen*/wiederherstellen, nicht selbst nach Hetzner archivieren (sonst schriebe er in denselben Pfad wie die Produktion). `instances: 1` genügt für den Test.

**F.4 — Restore beobachten:**

```bash
kubectl get pods -n restore-test   # einmalig, alle 1–2 Minuten wiederholen
# full-recovery-Job läuft → Completed, dann pantheon-pg-restore-1 Running
kubectl wait pod/pantheon-pg-restore-1 -n restore-test --for=condition=Ready --timeout=900s
kubectl cnpg status pantheon-pg-restore -n restore-test | grep -E "Status:|System ID"
```

**F.5 — Der Beweis — Original vs. Restore vergleichen:**

```bash
# System ID muss identisch sein (= dieselbe DB-Herkunft)
# DB-Größe muss identisch sein
kubectl exec -n restore-test pantheon-pg-restore-1 -c postgres -- \
  psql -U postgres -d app -c "SELECT pg_size_pretty(pg_database_size('app'));"
kubectl exec -n databases pantheon-pg-1 -c postgres -- \
  psql -U postgres -d app -c "SELECT pg_size_pretty(pg_database_size('app'));"
```

Erfolgskriterien: **identische System ID**, **identische DB-Größe**, Restore-Cluster auf **neuer Timeline** (Beweis für echtes Recovery, nicht Verbindung zum Original).

**F.6 — Aufräumen:**

```bash
kubectl delete namespace restore-test   # löscht Cluster, ObjectStore, Secret, ImageCatalog, PVCs in einem Rutsch
```

Folgenlos, weil nichts davon in Git steht — Produktion und GitOps-Zustand bleiben unberührt.

---

## Definition of Done

| # | Kriterium | Status |
|---|-----------|--------|
| 1 | cert-manager als Voraussetzung deployt (GitOps, gepinnt) | ✅ |
| 2 | Barman-Plugin gevendort + Renovate-annotiert, Pod läuft; Re-Vendor-Ablauf (B.7) einmal real durchlaufen | ✅ |
| 3 | Hetzner Object Storage Bucket + S3-Credentials | ✅ |
| 4 | SOPS-Secret verschlüsselt im Repo (kein Klartext) | ✅ |
| 5 | ObjectStore angelegt, Cluster mit `plugins:` aktiviert | ✅ |
| 6 | WAL-Archiving `OK`, ScheduledBackup `completed` | ✅ |
| 7 | **Restore-Test bestanden** (identische System ID + Größe) | ✅ |
| 8 | Test-Infrastruktur wieder entfernt | ✅ |

---

## Offene Punkte

- ✅ **Renovate-PRs für das Plugin** — erledigt durch B.7 als Standardweg (v0.13.0, v0.15.0 und v0.16.0 re-vendort, v0.14.0 war der Fehlgriff per Merge). Die `packageRule` in `renovate.json` ist umgesetzt (`matchFileNames: infrastructure/controllers/barman-plugin/**`, `dependencyDashboardApproval: true`, Labels `barman-manifest` und `needs-revendor`): Solche Pull-Requests entstehen nur nach Freigabe im Dependency Dashboard. Für v0.16.0 gab es deshalb keinen; Anlass war das Versionsradar.
- ✅ **Schedule täglich 02:00** — umgesetzt (`ScheduledBackup` läuft täglich, Backups `pantheon-pg-backup-<datum>020000`).
- **Alte `failed`-Backup-Objekte aufräumen:** Die `barmanObjectStore`-Altlasten aus der Zeit vor der Plugin-Umstellung (`kubectl get backup` unübersichtlich) können gesammelt gelöscht werden. Kosmetik.
- **Dokument-Backup (Storage Box):** erst mit Paperless-Migration relevant (siehe Architekturentscheidung 3).
---

## Storage-Vorfall während der Einrichtung (Lessons Learned)

Während der Cluster-Aktivierung trat ein Zustand auf, der lehrreich für künftige Eingriffe ist:

- **Symptom:** Rollout startete nicht, Cluster hing auf „Creating a new replica", `Ready=False`.
- **Erste Ursache:** Replica `pantheon-pg-2` hatte ein **read-only Dateisystem** (transienter iSCSI-Hänger auf einem Node — Trident/Backend selbst gesund). Postgres kann dann nicht schreiben, der Pod läuft oberflächlich `1/1`, ist aber funktional kaputt.
- **Zweite Ursache (das eigentliche Patt):** Nach `kubectl delete pvc pantheon-pg-2` hing das **PVC in „Terminating"** (Finalizer `kubernetes.io/pvc-protection`), weil der neu erstellte Pod dasselbe PVC wieder nutzte → Selbstblockade. Der Operator wartete ewig „Waiting for PVC to be removed".
- **Diagnose-Schlüssel:** `kubectl cnpg status` zeigte den wahren Grund im Klartext (nicht die einzelnen Conditions). Das Plugin ist Gold wert.
- **Lösung:** `kubectl delete pod pantheon-pg-2` (nur den Pod) → Pod gibt PVC frei → Finalizer löst → PVC gelöscht → Operator baut Pod + frisches PVC neu. **Kein** Eingriff an der Primary, **kein** manuelles Entfernen des Finalizers (hätte den laufenden Pod zerstört).
- **Merksatz:** Erst messen (`kubectl cnpg status`, `pg_stat_replication`, Volume-Schreibtest), dann heilen. Nie einen Finalizer entfernen, solange ein aktiver Pod das PVC nutzt.
---

## Stolperstein: Renovate-Tag-Bump vs. gevendortes Manifest (Sidecar-Gap)

**Befund (08.09.2026).** Nach dem Renovate-Merge auf v0.14.0 (Commit `a5a71fb`, nur Tag-Zeile) lief der Cluster wochenlang in diesem Zustand:

| Komponente | Version | Quelle im Manifest |
|-----------|---------|--------------------|
| Controller-Deployment `barman-cloud` | **v0.14.0** | Image-Zeile (von Renovate angehoben) |
| Sidecar in `pantheon-pg-1`/`-2` | **v0.13.0** | `SIDECAR_IMAGE` im Secret `plugin-barman-cloud-<hash>` (unangetastet) |
| CRDs/RBAC/Labels | v0.13.0 | Manifest-Körper (unangetastet) |

Gemessen mit dem `initContainers`-JSONPath aus Teil E. Backups liefen weiter (v0.14.0 hat das Sidecar-Verhalten nicht geändert) — deshalb fiel es nicht auf. Beim nächsten Release mit Sidecar-Änderung wäre die Diskrepanz zum Betriebsproblem geworden, ohne dass ein Log darauf hinweist.

**Warum kein Restart beim v0.14.0-Merge?** CNPG rollt die Instanzen nur, wenn sich die injizierte Pod-Spec ändert. Die stammt aus `SIDECAR_IMAGE`, nicht aus dem Controller-Image. Ein Tag-Bump ändert also nichts an den Postgres-Pods — der Controller läuft neu, das Sidecar bleibt. Erst der Re-Vendor auf v0.15.0 (neues Secret, neuer Hash) löste den erwarteten instanzweisen Rollout aus.

**Drei Regeln daraus:**
1. Plugin-Update = **B.7**, nie Merge-Button.
2. Verifikation über `initContainers`, nicht über das Controller-Deployment.
3. `renovate.json`-Regel (Offene Punkte, umgesetzt), damit der PR das Label trägt, das ihn als Hinweis statt Update kennzeichnet.
**Nebenbefund für Prüfskripte:** Seit Kubernetes 1.31 hat `kubectl get jobs` eine `STATUS`-Spalte **vor** `COMPLETIONS`. Filter wie `awk '$3 !~ /1\/1/'` treffen dann den Status und melden jeden Job. Korrekt: `awk '$3=="Failed"'`. Betroffen war `07-post-verify.sh` (behoben).

---

## Rezept-Changelog

- **1.3** (17.12.2026) — Plugin **v0.15.0 → v0.16.0** per Re-Vendor nach B.7 (`990dfed`): Diff 55 Zeilen (Secret-Hash, `SIDECAR_IMAGE`, additive CRD-Felder `zstd`/`s3AddressingStyle`/`sseCustomerKey`), keine Breaking Changes. Am Ziel geprüft: Controller und Sidecar in beiden Pods v0.16.0, CNPG meldet Plugin 0.16.0, Cluster healthy, WAL-Archivierung OK, Testbackup `pantheon-pg-20261217131225` completed. **Korrekturen:** Das Sidecar-Image liegt in einem **Secret** (`secretKeyRef`), nicht in einer ConfigMap (B.3, B.7, Stolperstein); Hinweis auf CLAUDE.md Regel 2 (Re-Vendor nur mit Ricos Ausnahme). Rollout: Die Primary wird ohne Switchover neu gestartet (`primaryUpdateMethod` Standard `restart`), nicht wie beschrieben umgeschaltet. `-w` in Teil E und F durch einmalige Abfragen bzw. `kubectl wait` ersetzt; Testbackup, `cnpg restart` und Teil F als Rico-Schritte gekennzeichnet. Platzhalter `#<PR>` aus dem Commit-Befehl entfernt. Offene Punkte: `packageRule` als umgesetzt markiert, toter Verweis auf `rezept-omni-manifest-sync-pantheon.md` entfernt. CNPG-Stand 1.30.2. Leerzeichen am Zeilenende entfernt.
- **1.2** (09.12.2026) — Korrektur A.1-Hinweis „Renovate & HelmRelease“: Die Annahme, der flux-Manager erfasse HelmReleases ohne weitere Konfiguration, war falsch (Standardmuster nur `gotk-components.yaml`, die in `ignorePaths` steht). Abhilfe: `flux.managerFilePatterns` in `renovate.json`. cert-manager läuft seit 09.12.2026 auf v1.20.5 (Beispiel-Manifest in A.1 zeigt den Stand der Erstfassung).
- **1.1** (08.09.2026) — Plugin auf **v0.15.0** per Re-Vendor. Neu: **B.7** (Re-Vendor-Ablauf mit Diff, Annotation, Rollout-Begleitung, `initContainers`-Erfolgskriterium). B.3-Hinweis verschärft: Manifest trägt Controller- **und** Sidecar-Image, Renovate-PR ist nie mergebar. Teil E um Sidecar-Prüfung ergänzt. Neuer Abschnitt **Stolperstein Sidecar-Gap** mit Messung (Controller v0.14.0 / Sidecar v0.13.0 nach Tag-Merge). Offene Punkte: Schedule täglich ✅, Renovate-Plugin-PR ✅, `packageRule` als konkreter Rest. Nebenbefund `kubectl get jobs` STATUS-Spalte.
- **1.0** — Erstfassung. DB-Off-site-Backup via CNPG Barman Cloud Plugin v0.12.0 → Hetzner Object Storage (FSN1). cert-manager v1.20.3 und Plugin als Voraussetzungen GitOps-konform deployt. SOPS-Secret, ObjectStore, `plugins:`-Aktivierung, ScheduledBackup auf `method: plugin`. WAL-Archiving verifiziert, Restore-Test bestanden (identische System ID, 7830 kB = 7830 kB). Storage-Vorfall (read-only Volume + PVC-Terminating-Patt) dokumentiert. Plugin-Weg gewählt, weil In-Tree `barmanObjectStore` in CNPG 1.30 entfernt wurde (Upgrade fiel real in den Einrichtungszeitraum).
