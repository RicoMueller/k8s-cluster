# Kochrezept: Rückbau des Testsystems paperless-test

> Entfernt das Paperless-ngx-Testsystem (Namespace `paperless-test`) vollständig aus Pantheon: Flux-Kustomization, Workloads, beide iSCSI-LUNs auf dem QNAP, das statische NFS-PV, die Homepage-Kachel, Datenbank und Rolle `paperless_test` in `pantheon-pg` sowie den lokalen DNS-Eintrag. Das Produktivsystem `paperless` bleibt unberührt — jeder Block prüft das ausdrücklich.

*Rezeptversion: 1.1 — Dezember 2026 · Cluster: Pantheon*

> **Status:** Entwurf vom 18.12.2026, noch kein Block begonnen. Der Bestand unten ist am 18.12.2026 im Cluster abgefragt worden; Teil 0 wiederholt die Abfrage vor dem ersten Commit.

> **Reihenfolge der Vorhaben (CLAUDE.md: sequenziell).** Laufendes Vorhaben ist OpenCloud (Block I). Der Rückbau ist klein (ein Abend), aber nicht dringend. **Entschieden 18.12.2026:** Start erst nach OpenCloud Block I, Docmost und OpenProject (Entscheidung 4).

---

## Inhalt

- **Zweck** · **Entscheidungen** · **Bestand** · **Blockplan**
- **Teil 0** — Vorab-Checks *(Claude Code, nur lesend)*
- **Block A** — App, Speicher und Homepage-Kachel entfernen *(Claude Code; Push: Rico)*
- **Block B** — Außerhalb des Repositorys *(Rico)*
- **Block C** — Datenbank und Rolle entfernen *(Claude Code; Push: Rico)*
- **Block D** — Dokumentation *(Claude Code)*
- **Definition of Done** · **Rückweg** · **Changelog**

---

## Zweck

Das Testsystem diente als Spiegel des Produktivbestands für den Sprung auf Paperless-ngx v3. Der Sprung ist erledigt; Test und Produktiv laufen beide auf `3.6.2`. Das Testsystem belegt seither nur noch:

- 55 Gi iSCSI-Kapazität auf dem QNAP (zwei LUNs),
- eine Datenbank im Shared-Cluster `pantheon-pg` (mit WAL und Base-Backups nach Hetzner),
- eine **Kopie aller Produktivdokumente** — personenbezogene Daten an einer zweiten Stelle ohne eigenen Nutzen,
- Renovate-Aufmerksamkeit (Renovates Kubernetes-Manager erfasst die `image:`-Zeilen auch ohne Marker; die Commits `33e2347`, `775fc5f`, `1121cd3` haben den Test-Tag mit angehoben).

Ergebnis dieses Rezepts: Nichts mehr von `paperless-test` im Cluster, auf dem QNAP, in `pantheon-pg`, im DNS oder auf der Homepage; das Repository enthält es nur noch in der Git-Historie.

## Entscheidungen *(Rico, 18.12.2026)*

| # | Frage | Vorschlag | Entscheidung |
|---|---|---|---|
| 1 | Wird das Testsystem noch gebraucht? | **Nein, rückbauen.** Für künftige große Versionssprünge lässt es sich aus der Git-Historie wieder aufbauen (siehe *Rückweg*). | **Rückbauen** |
| 2 | Schlussarchiv von Datenbank und Medien vor dem Rückbau? | **Nein.** Der Bestand ist ein Spiegel des Produktivsystems, das selbst über Barman, QNAP-Snapshots und Off-site gesichert ist. Ausnahme: Rico hat im Testsystem eigene, nicht im Produktivsystem vorhandene Daten angelegt — dann vorher Archiv (Muster: Docmost-Rezept H.1). | **Kein Archiv** |
| 3 | Darf Claude Code die beiden SOPS-Dateien per `git rm` entfernen? | **Ja.** Der Inhalt wird weder gelesen noch verändert, nur die Datei gelöscht (Grenzfall zu harter Regel 2, daher ausdrücklich). Alternativ führt Rico die beiden `git rm` selbst aus. | **Claude Code entfernt die Dateien per `git rm`** |
| 4 | Zeitpunkt | Nach OpenCloud Block I oder in einer Wartezeit von OpenCloud Block J. | **Nach OpenCloud Block I, Docmost und OpenProject** |

## Bestand *(Ist am 18.12.2026)*

| Objekt | Ort | Was beim Rückbau passiert |
|---|---|---|
| Flux-Kustomization `apps-paperless-test` (`prune: true`) | `clusters/pantheon/apps-paperless-test.yaml` | Datei weg → `flux-system` entfernt die Kustomization → deren Finalizer räumt alle verwalteten Objekte ab |
| Namespace `paperless-test` (baseline) | `apps/pantheon/paperless-test/namespace.yaml` | wird gelöscht, mit allem darin |
| Deployments `paperless`, `paperless-redis`; Services; HTTPRoute `paperless-test.pantheon.local` | `apps/pantheon/paperless-test/` | werden gelöscht |
| Secret `paperless-secret` (SOPS) | `apps/pantheon/paperless-test/paperless-test-secret.yaml` | wird gelöscht |
| PVC `paperless-data` 5 Gi → PV `pvc-cfba1979-ea0e-4ca5-87bf-e642e4e2a69e` | `qnap-iscsi`, `reclaimPolicy: Delete` | **Trident löscht die LUN endgültig** |
| PVC `paperless-media` 50 Gi → PV `pvc-251e7746-bfe2-4f03-aede-763e6e258732` | `qnap-iscsi`, `reclaimPolicy: Delete` | **Trident löscht die LUN endgültig** |
| PV `paperless-backup-test-nfs` (clusterweit, `Retain`, `ro`) + PVC `paperless-backup-ro` | `apps/pantheon/paperless-test/backup-nfs-test.yaml` | PV-Objekt wird gelöscht; die NFS-Freigabe `/paperless-backup` bleibt unberührt (statisches PV, `Retain`, nur lesend eingehängt) |
| `Database` `paperless-test` → `paperless_test` | `infrastructure/controllers/databases/pantheon-pg/paperless-test-database.yaml` | Block C, über `ensure: absent` |
| `DatabaseRole` `paperless-test` → `paperless_test` | `…/pantheon-pg/paperless-test-role.yaml` | Block C, über `ensure: absent` |
| Secret `paperless-test-db-role` (SOPS) | `…/pantheon-pg/paperless-test-db-role-secret.yaml` | Block C, Datei entfernen |
| Homepage-Gruppe „Test" mit Kachel Paperless-ngx | `apps/pantheon/homepage/configmap.yaml` (`services.yaml` und Layout in `settings.yaml`) | Gruppe entfernen, `config-revision` anheben |
| DNS-Eintrag `paperless-test.pantheon.local` → `192.168.178.224` | lokaler DNS (kein Wildcard: ein unbekannter Name unter `pantheon.local` löst nicht auf) | Block B, Rico |
| Kommentar „Muster paperless-test" | `apps/pantheon/opencloud/migration/seed-nfs.yaml` | Block D, Verweis auf Git-Historie |

**Nicht betroffen (Gegenprobe in jedem Block):** Namespace `paperless`, dessen PVs `pvc-35d350fe-…` (data), `pvc-7ae89907-…` (media), `paperless-backup-nfs`, `paperless-consume-nfs`; Datenbank und Rolle `paperless`.

### Warum zwei Schritte für die Datenbank?

CNPG löscht beim Entfernen der CRs **nichts** in PostgreSQL: `databaseReclaimPolicy` und `databaseRoleReclaimPolicy` stehen standardmäßig auf `retain` (geprüft per `kubectl explain` am 18.12.2026). Deshalb zuerst `ensure: absent` (CNPG führt `DROP DATABASE` bzw. `DROP ROLE` aus), am Ziel prüfen, und erst danach die Dateien entfernen. Datenbank vor Rolle, weil die Rolle Eigentümerin der Datenbank ist.

> **Befund Barman:** In `infrastructure/controllers/databases/pantheon-pg/` ist keine `retentionPolicy` gesetzt. Die Datenbank `paperless_test` bleibt daher in den bisherigen Base-Backups und WAL-Archiven auf Hetzner enthalten, bis dort aufgeräumt wird. Das ist kein Blocker für dieses Rezept, aber ein eigener Punkt für später (siehe *Bewusst zurückgestellt*).

## Blockplan

| Block | Inhalt | Rico aktiv | Claude Code | HALTs | Wirkung im Cluster |
|---|---|---|---|---|---|
| 0 | Rezept einchecken, Bestand und Unabhängigkeit vom Produktivsystem prüfen | ~2 Min | ~10 Min | 1 | keine |
| A | Flux-Kustomization, App-Verzeichnis, Homepage-Gruppe entfernen | Push freigeben | ~15 Min | 0 | Testsystem weg, LUNs gelöscht |
| B | DNS-Eintrag, QNAP-Sichtprüfung, Lesezeichen | ~10 Min | — | 0 | — |
| C | Datenbank, dann Rolle auf `absent`; danach Dateien entfernen | 3× Push freigeben | ~20 Min | 0 | `paperless_test` gedroppt |
| D | CLAUDE.md, Kommentar in OpenCloud, Rezept abschließen | Push freigeben | ~5 Min | 0 | keine |

---

# Teil 0 — Vorab-Checks *(Claude Code, nur lesend; 1 HALT)*

## 0.1 — Arbeitsstand und Rezept

```bash
git status -sb && git pull --rebase
git add docs/rezepte/rezept-paperless-test-rueckbau.md
git commit -m "docs(paperless): add recipe for removing paperless-test"
```

## 0.2 — Bestand erneut abfragen

```bash
kubectl get kustomization -n flux-system apps-paperless-test
kubectl get deploy,pvc,httproute -n paperless-test
kubectl get pv | grep -E "NAME|paperless"
kubectl get tridentvolume -n trident | grep -E "cfba1979|251e7746"
kubectl get database,databaserole -n databases | grep -E "NAME|paperless"
```

Erwartung: genau die Objekte aus der Tabelle *Bestand*. Weicht etwas ab (zusätzliches PVC, anderes PV, weitere Kustomization): **anhalten**, Befund an Rico.

## 0.3 — Unabhängigkeit vom Produktivsystem

```bash
# Kein Manifest außerhalb des Test-Verzeichnisses verweist auf paperless-test (außer den bekannten Stellen)
grep -rn "paperless-test\|paperless_test" --exclude-dir=.git --exclude-dir=wartung --exclude-dir=legacy . \
  | grep -v "^./apps/pantheon/paperless-test/" | grep -v "^./docs/rezepte/"
# Erwartung: nur CLAUDE.md, clusters/pantheon/apps-paperless-test.yaml,
#   pantheon-pg/{kustomization,paperless-test-*}.yaml, homepage/configmap.yaml, opencloud/migration/seed-nfs.yaml

# Produktiv: Ausgangslage für die Gegenprobe festhalten
kubectl get deploy -n paperless
kubectl get pvc -n paperless
```

Erwartung: Produktiv-Deployments `READY 1/1`, alle Produktiv-PVCs `Bound` auf eigenen PVs (siehe *Nicht betroffen*).

## 0.4 — ⏸ HALT: Entscheidungen

> ✅ Entscheidungen am 18.12.2026 eingetragen (kein Archiv). Beim Start nur kurz bestätigen lassen, dass sie noch gelten.
>
> **⏸ HALT [Rico]** Entscheidungen 1–4 in die Tabelle eintragen. Bei Entscheidung 2 = „Archiv": zuerst Archiv nach dem Muster Docmost-Rezept H.1 (Datenbank `paperless_test`, Medien aus `/usr/src/paperless/media`), dann weiter.
>
> **Fortsetzungssatz:** „Entscheidungen eingetragen, weiter mit Block A."

---

# Block A — App, Speicher und Homepage-Kachel entfernen *[Claude Code; Push: Rico gibt frei]*

> **Ab dem Push nicht mehr umkehrbar:** Mit dem Prune löscht Trident beide LUNs.

## A.1 — Änderungen

```bash
git rm clusters/pantheon/apps-paperless-test.yaml
git rm -r apps/pantheon/paperless-test/
```

`apps/pantheon/homepage/configmap.yaml`:
- in `services.yaml` die Gruppe `- Test:` mit der Kachel `Paperless-ngx` (`http://paperless-test.pantheon.local/`) entfernen,
- in `settings.yaml` unter `layout` den Eintrag `Test:` (`style: row`, `columns: 1`) entfernen.

`apps/pantheon/homepage/deployment.yaml`: `pantheon.rm-it.org/config-revision` auf `"JJJJ-MM-TT-paperless-test-removed"` (Datum des Abends) setzen.

## A.2 — Prüfen und committen

```bash
kubectl kustomize apps/pantheon/homepage/ > /dev/null && echo BUILD_OK
git add apps/pantheon/homepage/configmap.yaml apps/pantheon/homepage/deployment.yaml
git commit -m "chore(paperless): remove paperless-test app and storage"
git show --stat HEAD          # Rico zeigen, Freigabe abwarten
```

## A.3 — Push und Reconcile *(nach Freigabe)*

```bash
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl wait --for=delete namespace/paperless-test --timeout=10m
flux reconcile kustomization apps-homepage --with-source
kubectl rollout status deploy/homepage -n homepage --timeout=5m
```

## A.4 — Verifikation *(Ist vs. Erwartung)*

| Prüfung | Befehl | Erwartung | Ist |
|---|---|---|---|
| Flux-Kustomization weg | `kubectl get kustomization -n flux-system apps-paperless-test` | `NotFound` | |
| Namespace weg | `kubectl get ns paperless-test` | `NotFound` | |
| PVs weg | `kubectl get pv \| grep paperless-test` | leer | |
| Statisches NFS-PV weg | `kubectl get pv paperless-backup-test-nfs` | `NotFound` | |
| Trident-Volumes weg | `kubectl get tridentvolume -n trident \| grep -E "cfba1979\|251e7746"` | leer | |
| Produktiv läuft | `kubectl get deploy -n paperless` | wie in 0.3, `1/1` | |
| Produktiv-PVCs | `kubectl get pvc -n paperless` | wie in 0.3, alle `Bound` | |
| Homepage | `kubectl get cm -n homepage -o yaml \| grep -c paperless-test` | `0` | |

Hängt der Namespace in `Terminating` (Zeitlimit in A.3 überschritten): **anhalten**, nichts von Hand löschen. Befund mit `kubectl get ns paperless-test -o yaml` (Abschnitt `status.conditions`) und `kubectl get pv | grep paperless-test` an Rico.

---

# Block B — Außerhalb des Repositorys *(Rico)*

1. **DNS:** Eintrag `paperless-test.pantheon.local` → `192.168.178.224` dort löschen, wo die `*.pantheon.local`-Namen gepflegt werden (es gibt keinen Wildcard; jeder Name ist einzeln eingetragen).
   Gegenprobe (Claude Code): `dscacheutil -q host -a name paperless-test.pantheon.local` → keine Ausgabe (ggf. nach Ablauf des DNS-Caches).
2. **QNAP:** In *Speicher & Snapshots* prüfen, dass die beiden Trident-LUNs (`…cfba1979…` 5 GB, `…251e7746…` 50 GB) nicht mehr existieren und der Speicherplatz freigegeben ist. Die Freigabe `/paperless-backup` ist weiterhin vorhanden.
3. **Browser und Passwortmanager:** Lesezeichen und Eintrag „Paperless Test" (Admin-Konto des Testsystems) archivieren.

---

# Block C — Datenbank und Rolle entfernen *[Claude Code; Push: Rico gibt frei]*

Hilfsabfrage für alle Prüfungen in diesem Block:

```bash
P=$(kubectl get cluster pantheon-pg -n databases -o jsonpath='{.status.currentPrimary}')
kubectl exec -n databases "$P" -c postgres -- psql -tAc "SELECT datname FROM pg_database WHERE datname LIKE 'paperless%'"
kubectl exec -n databases "$P" -c postgres -- psql -tAc "SELECT rolname FROM pg_roles WHERE rolname LIKE 'paperless%'"
```

Vorher-Erwartung: `paperless` und `paperless_test` in beiden Abfragen.

## C.1 — Datenbank auf `absent`

In `infrastructure/controllers/databases/pantheon-pg/paperless-test-database.yaml` unter `spec` ergänzen: `ensure: absent`.

```bash
kubectl kustomize infrastructure/controllers/databases/pantheon-pg/ > /dev/null && echo BUILD_OK
git add infrastructure/controllers/databases/pantheon-pg/paperless-test-database.yaml
git commit -m "chore(databases): drop paperless_test database"
git show --stat HEAD          # Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-databases-cluster --with-source
```

| Prüfung | Erwartung | Ist |
|---|---|---|
| `pg_database` | nur `paperless` | |
| `kubectl get database paperless-test -n databases` | `APPLIED true`, keine Fehlermeldung | |
| `kubectl get database paperless -n databases` | `APPLIED true` | |

## C.2 — Rolle auf `absent`

In `paperless-test-role.yaml` den Wert `ensure: present` auf `ensure: absent` ändern; Build, Commit `chore(databases): drop paperless_test role`, Freigabe, Push, Reconcile wie in C.1.

| Prüfung | Erwartung | Ist |
|---|---|---|
| `pg_roles` | nur `paperless` | |
| `kubectl get databaserole paperless-test -n databases` | `APPLIED true`, keine Fehlermeldung | |

Meldet die Rolle einen Fehler (z. B. „role … cannot be dropped because some objects depend on it"): **anhalten**, Meldung an Rico.

## C.3 — Dateien entfernen

```bash
git rm infrastructure/controllers/databases/pantheon-pg/paperless-test-database.yaml \
       infrastructure/controllers/databases/pantheon-pg/paperless-test-role.yaml \
       infrastructure/controllers/databases/pantheon-pg/paperless-test-db-role-secret.yaml
# kustomization.yaml: die drei Zeilen paperless-test-* entfernen
kubectl kustomize infrastructure/controllers/databases/pantheon-pg/ > /dev/null && echo BUILD_OK
git add infrastructure/controllers/databases/pantheon-pg/kustomization.yaml
git commit -m "chore(databases): remove paperless-test role and database manifests"
git show --stat HEAD          # Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-databases-cluster --with-source
```

| Prüfung | Erwartung | Ist |
|---|---|---|
| `kubectl get database,databaserole -n databases \| grep paperless-test` | leer | |
| `kubectl get secret`-Prüfung | entfällt (harte Regel 2); Flux entfernt das Secret per Prune | — |
| `kubectl get kustomization -n flux-system infrastructure-databases-cluster` | `READY True` | |
| `kubectl get cluster pantheon-pg -n databases` | `Cluster in healthy state` | |
| `pg_database`, `pg_roles` | weiterhin nur `paperless` (plus übrige Apps) | |

Das SOPS-Secret bleibt in der Git-Historie; die Rolle existiert nicht mehr, der Wert ist wertlos.

---

# Block D — Dokumentation *[Claude Code]*

- `CLAUDE.md`, Repository-Karte: `paperless-test` aus der Zeile `apps/pantheon/<name>/` streichen.
- `apps/pantheon/opencloud/migration/seed-nfs.yaml`: „(Muster paperless-test)" → „(Muster des früheren paperless-test, siehe Git-Historie)". Nur Kommentar, keine Wirkung im Cluster.
- Dieses Rezept: Blockplan ✅ + Datum, *Ist*-Spalten ausfüllen, Changelog.

```bash
git add CLAUDE.md apps/pantheon/opencloud/migration/seed-nfs.yaml docs/rezepte/rezept-paperless-test-rueckbau.md
git commit -m "docs(paperless): document removal of paperless-test"
```

---

## Definition of Done

- [ ] Kein Objekt mit `paperless-test` im Cluster (Kustomization, Namespace, PVs, Trident-Volumes, CNPG-CRs)
- [ ] Beide LUNs auf dem QNAP gelöscht, Speicher frei; `/paperless-backup` unverändert
- [ ] Datenbank und Rolle `paperless_test` in `pantheon-pg` gedroppt
- [ ] Produktivsystem `paperless` unverändert lauffähig (Gegenprobe A.4 und C.3)
- [ ] Homepage ohne Gruppe „Test"; DNS-Eintrag entfernt
- [ ] CLAUDE.md und Kommentare aktualisiert

## Rückweg

- **Vor dem Push in A.3:** `git reset --soft HEAD~1` auf dem lokalen, ungepushten Commit genügt; im Cluster ist nichts passiert.
- **Nach A.3:** Die Daten des Testsystems sind weg. Ein neues Testsystem entsteht mit `git revert` der Commits aus Block A und C (in umgekehrter Reihenfolge, Datenbank zuerst) als leeres System; der Bestand kommt wie beim Erstaufbau per Spiegel-Import aus `/paperless-backup`. Dafür braucht es neue Secrets von Rico.

## Bewusst zurückgestellt

| Punkt | Risiko bis dahin |
|---|---|
| Barman-`retentionPolicy` für `pantheon-pg` | Alte Base-Backups und WALs (auch mit `paperless_test`) bleiben unbegrenzt auf Hetzner; wachsender Speicherbedarf |
| Neues Testverfahren für künftige Paperless-Sprünge (z. B. kurzlebiger Namespace nur für die Dauer eines Tests) | Kein Testsystem bis zum Bedarf; Renovate-Pull-Requests nur nach Release-Notes-Prüfung mergen |

## Rezept-Changelog

| Version | Datum | Änderung |
|---|---|---|
| 1.0 | 18.12.2026 | Erstfassung nach Bestandsaufnahme im Cluster |
| 1.1 | 18.12.2026 | Entscheidungen 1–4 von Rico eingetragen |
