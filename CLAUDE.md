# Pantheon — Arbeitsanweisungen für Claude Code

Dieses Repository (`github.com/RicoMueller/k8s-cluster`) ist die einzige Quelle der Wahrheit für den Kubernetes-Cluster **Pantheon**: 7 Talos-Nodes (3 Control Plane, 4 Worker), verwaltet über Sidero Omni, Cilium mit Gateway API, Flux CD mit SOPS/age, CloudNativePG-Cluster `pantheon-pg`, Storage über QNAP (iSCSI/NFS), externer Zugang über Cloudflare Tunnel + Access, Renovate läuft im Cluster. Pantheon ist zugleich ein DevOps-Portfolio: Nachvollziehbarkeit und Dokumentation zählen so viel wie die Infrastruktur.

Sprache im Gespräch: **Deutsch**. Abkürzungen ausschreiben (z.B. „Pull Request", nicht „PR"); nur „MVP" darf abgekürzt bleiben.

## Rollenverteilung

| Rico | Claude Code |
|---|---|
| Secrets erzeugen, verschlüsseln, ändern | Manifeste anlegen und ändern |
| `git push` freigeben (Push auf `main` = Flux spielt ein) | Build-Checks, Commits |
| Weboberflächen: Omni-Anmeldung, Cloudflare-Dashboard, Admin-Oberflächen von Apps | Lesende Prüfungen im Cluster (`kubectl get/describe/logs`, `flux get`) |
| Entscheidungen bei Abweichungen vom Rezept | Abweichungen erkennen, beschreiben, Vorschlag machen |

## Harte Regeln

1. **Nur GitOps.** Den Cluster nie direkt verändern: kein `kubectl apply/delete/edit/patch/replace`. Jede Änderung läuft über Commit → Push (Rico gibt frei) → `flux reconcile kustomization flux-system --with-source`.
2. **Secrets nie anfassen.** Kein `sops` ausführen, keine Datei mit `kind: Secret` anlegen oder ändern, kein `kubectl get secret`. Verschlüsselte Dateien darf ich lesen und prüfen, ob jede Wertzeile mit `ENC[` beginnt. Braucht ein Schritt ein Secret: anhalten und Rico einen vollständigen, kopierfertigen Befehlsblock geben.
3. **Pushen nur mit Freigabe.** Vorher immer `git pull --rebase`. Nie `--force`, nie `git reset --hard` auf geteilte Historie.
4. **Keine Renovate-Branches mergen** und keine Renovate-Pull-Requests bearbeiten, außer Rico verlangt es ausdrücklich. Für gevendorte Manifeste gelten eigene Abläufe (siehe Repository-Karte).
5. **Verify-then-document.** Erfolg nie aus Logs oder grünen Statusanzeigen ableiten, sondern am Ziel prüfen (Ressource existiert, Wert stimmt, Datei ist da). Ergebnisse immer als *Ist vs. Erwartung* berichten.
6. **Rezept folgen, nicht improvisieren.** Weicht ein Ergebnis vom Rezept ab: anhalten, Befund beschreiben, Vorschlag machen, auf Rico warten. Bestätigte Abweichungen als Korrektur ins Rezept (Changelog) übernehmen.
7. **Kein spekulatives Tooling.** Nur hinzufügen, was der aktuelle Schritt braucht.

## Arbeitsweise

- Sitzungen sind kurz (~30 Minuten, ein „Abend" je Sitzung) und **sequenziell**: ein Vorhaben zur Zeit.
- Zu Beginn: `git status -sb` und `git pull --rebase`; offene fremde Änderungen nicht anfassen, sondern melden.
- Am Ende eines Abends: Stand zusammenfassen (erledigt, offen, Befunde) und im Rezept in der Abendtabelle ✅ + Datum setzen.
- **Befehle für Rico** ohne Platzhalter wie `<VERSION>` (bash liest `<` als Umleitung). Stattdessen Variablen oben im Block setzen.
- **Keine endlosen Befehle:** kein `-w`/`--watch`/`logs -f`. Stattdessen `kubectl rollout status … --timeout=…`, `kubectl wait … --timeout=…` oder einmalige Abfragen. `kubectl run`/`exec` ohne `-t`.
- `kubectl` läuft über Omni (OIDC). Meldet `kubectl` einen Anmeldefehler oder will einen Browser öffnen: Rico um die Anmeldung bitten, nicht umgehen.

## Konventionen für Manifeste

- Image-Tags immer konkret pinnen (nie `latest`, `stable`, `beta`, `canary`), `imagePullPolicy: IfNotPresent`, darüber den Marker `# renovate: datasource=docker depName=<image>`. Der Marker ist Konvention — Renovates Kubernetes-Manager erfasst jede `image:`-Zeile in `*.yaml` ohnehin.
- Workloads in `apps/pantheon/<name>/` mit eigener `kustomization.yaml`; **pro App eine Flux-Kustomization** `clusters/pantheon/apps-<name>.yaml` (Vorlage: `apps-paperless.yaml`: `interval: 10m`, `prune: true`, `wait: false`, `decryption: sops/sops-age`). Eine gemeinsame `apps/pantheon/kustomization.yaml` gibt es nicht.
- Datenbanken deklarativ über CNPG-CRDs (`DatabaseRole`, `Database`) in `infrastructure/controllers/databases/pantheon-pg/`; in deren `kustomization.yaml` Secret und Rolle **vor** der Datenbank.
- PodSecurity: `restricted`-konform, wo das Image es zulässt; sonst Namespace auf `baseline` mit Begründung im Kommentar.
- Routing über `HTTPRoute` an `pantheon-gateway` (Namespace `default`).
- Per `subPath` eingehängte ConfigMaps (z.B. Homepage) aktualisieren sich im laufenden Pod nie. Bei Änderungen an der ConfigMap die Annotation `pantheon.rm-it.org/config-revision` im Pod-Template anheben (Homepage: `apps/pantheon/homepage/deployment.yaml`), nie `kubectl rollout restart` (Flux entfernt dessen Annotation beim nächsten Reconcile und startet den Pod erneut).
- **Keine `Job`-Objekte mit Renovate-erfassten Images** in Flux-Pfaden: `Job.spec.template` ist unveränderlich, ein Tag-Bump blockiert dann den Sync. Migrationen als initContainer.
- Vor jedem Commit: `kubectl kustomize <verzeichnis> > /dev/null && echo BUILD_OK`; JSON mit `python3 -m json.tool` prüfen.

## Commits

- Conventional Commits wie in der bestehenden Historie: `feat(<scope>): …`, `fix(<scope>): …`, `chore(<scope>): …`, `docs(<scope>): …`. Betreffzeile Englisch, Imperativ, höchstens 72 Zeichen; Body darf Deutsch sein.
- Scope = Komponente (`affine`, `databases`, `renovate`, `paperless`, …).
- Ein Commit je in sich geschlossenem Rezeptschritt. Nur die Dateien des Schritts stagen, nie `git add -A`.
- Vor dem Push Rico die Commit-Message und `git show --stat HEAD` zeigen.

## Repository-Karte

| Pfad | Inhalt | Hinweis |
|---|---|---|
| `clusters/pantheon/` | Flux-Bootstrap und eine Flux-Kustomization je Komponente | `flux-system` liest dieses Verzeichnis |
| `apps/pantheon/<name>/` | Workloads (homepage, paperless, paperless-test, …) | |
| `infrastructure/controllers/<bereich>/<komponente>/` | Controller und Plattform | flache Struktur |
| `infrastructure/controllers/databases/pantheon-pg/` | CNPG-Cluster, ImageCatalog, Backups, Rollen, Datenbanken | Änderungen hier wirken sofort auf den Shared-Cluster |
| `infrastructure/controllers/barman-plugin/` | gevendortes Release-Manifest | nie nur den Tag anheben; Re-Vendor nach `rezept-cnpg-backup` B.7 |
| `infrastructure/controllers/storage/qnap-iscsi/` | gevendortes Trident-Chart | Image-Bump wirkt nur mit `version`-Bump in `Chart.yaml` |
| `omni/` | Talos-/Omni-Konfiguration, gerenderte Manifeste | nicht anfassen ohne Auftrag; Wartungsfenster-Thema |
| `legacy/`, `*/legacy/` | Altbestand vor Pantheon | wird nicht reconciled, nicht ändern |
| `docs/rezepte/` | ausführbare Rezepte | Rezept des laufenden Vorhabens ist die Arbeitsgrundlage |
| `renovate.json` | Renovate-Regeln | Regeln mit `description` im bestehenden Stil |
| `tls.key`, `tls.crt` | lokal, ignoriert | nie lesen |
| `wartung/` | Wartungsskripte (`wartung/scripts/`, Einstieg `README.md`), Rezepte und Protokolle des Wartungsfensters | lokal, per `.gitignore` ausgeschlossen; nie `git add -f`; `~/scripts` verweist hierher |

## Wartungsfenster

Monatlich am letzten Sonntag (nächstes, abweichend: 10.01.2027). Arbeitsgrundlage liegt lokal in `wartung/`: zuerst `wartung/scripts/README.md`, dann das darin genannte Rezept. Die Skripte ändern Cluster, QNAP, Proxmox und Gäste und führt **nur Rico** aus; ich bereite Aufrufe vor, lese Ausgaben und prüfe nach. Selbst ausführen darf ich nur lesende Modi ohne Passworteingabe (`qnap-wartung.sh --nur-pruefen` und `--trocken`, `07-post-verify.sh --skip-write-test`). Startprompt fürs nächste Fenster: Rezept Abschnitt 0.4a; Umfang, Vorbereitung und offene Punkte: `wartung/merkliste-wartungsfenster.md`; Wartungslogs in `wartung/logs/`. Inhalte aus `wartung/` nie in versionierte Dateien, Commits oder Pull Requests übernehmen.

## Laufendes Vorhaben

**Docmost** (Wiki, löst AFFiNE ab): `docs/rezepte/rezept-docmost-pantheon.md`. Der Stand steht im Blockplan des Rezepts. **Stand 22.12.2026:** Teil 0 bis D ✅ (bewusst vor Abschluss von OpenCloud Block I begonnen, Rezept-Changelog 1.1; Greenfield ohne AFFiNE-Umzug, Entscheidung 11). E ✅ (Partner angemeldet, Reset-Mail bewusst nicht getestet). F ✅ 22.12.2026 (Nachtlauf, Restore-Probe, Barman). G ✅ (Space „Klarteo“, Live-Test zu zweit grün). **Weiter mit Block H** frühestens 04.01.2027; Bedingung: Off-site ≥ 7 Nächte in Folge erfolgreich (frühestens ab 28.12.2026 erfüllt) und Restore-Probe ≤ 7 Tage alt. Achtung: Leere POSTs kommen über `cloudflared` chunked ohne `Content-Type` an → `HTTPRoute` setzt `text/plain` (Rezept, Stolperstein 1). Blöcke laufen bis zum nächsten ⏸ HALT durch; Schritte für Rico mit kopierfertigem Block oder genauem Klickpfad übergeben. `cloudflared` führt nur Rico aus.

**OpenCloud** (`docs/rezepte/rezept-opencloud-pantheon.md`) ruht: Block I ✅ 25.12.2026 (Bandordner über die Gruppe `band` geteilt; weitere Bandkonten legt Rico nach I.4 an, nur Aufnahme in die Gruppe). Block K ✅ 26.12.2026 (Volltextsuche mit Tika). Weiter mit Block J (Entscheidungstor) frühestens 07.01.2027. Dropbox erst nach dem Entscheidungstor kündigen.

AFFiNE ist abgeschlossen (`docs/rezepte/rezept-affine-pantheon.md`); offen ist dort nur der erste Renovate-Pull-Request.
