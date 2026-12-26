# Kochrezept: OpenCloud auf Pantheon (Dropbox-Ablösung)

> OpenCloud als Dateiablage auf dem Pantheon-Cluster, um die bestehende Dropbox abzulösen und anschließend zu kündigen — bedienbar wie Dropbox: Browser, Desktop-Client auf dem Mac, Apps auf iPhone/Android, innerhalb und außerhalb des Heimnetzes. Login über Keycloak (mit Zwei-Faktor), **ohne** Cloudflare-Access-OTP davor, damit die Apps funktionieren. Alle Systemmails (Keycloak: Passwort vergessen, Einladung von Gästen; OpenCloud: Freigabe-Benachrichtigungen) gehen als **`noreply@rm-it.org`** über das IONOS-Postfach, das AFFiNE bereits nutzt. Inklusive vollständiger, per Inhalts-Hash geprüfter Migration aus Dropbox und einem Backup, das den Verzicht auf Dropbox trägt.
>
> Das Rezept ist in **Blöcke** geschnitten, die Claude Code jeweils in einem Stück abarbeitet. Unterbrechungen gibt es nur an den markierten **⏸ HALT**-Punkten — dort, wo Rico eingreifen muss (Secrets, Weboberflächen, `cloudflared`, Geräte, unumkehrbare Entscheidungen). Ablageort im Repo: `docs/rezepte/rezept-opencloud-pantheon.md`.

*Rezeptversion: 1.15 — 26.12.2026 · Cluster: Pantheon · Zielversion: OpenCloud 9.1.x (Production-Linie; bis 18.11.2026 7.2.x)*

> **Status:** Nicht live verifiziert. Version 1.2 enthält die Ergebnisse und Entscheidungen aus Teil 0 (16.11.2026, Details in `apps/pantheon/opencloud/UPSTREAM.md`). Version 1.1 ist gegen den Repository-Stand vom 16.11.2026 abgeglichen (Commit `1a72f8c`): Gateway nur mit HTTP-Listener `http`, cert-manager über `infrastructure-cert-manager`, Tunnel `pantheon-apps` mit Catch-all auf `cilium-gateway-pantheon-gateway:80`, `.sops.yaml` verschlüsselt `data`/`stringData` in jeder `*.yaml`, IONOS-SMTP für AFFiNE live seit 13.11.2026 (SPF, DKIM `s1-ionos`, DMARC `p=none`). Faktenbasis OpenCloud: Dokumentation 7.2 (Keycloak-, External-IdP-, PosixFS-, Notifications-, App-Token-, Link-Passwort-Seiten), README von `opencloud-eu/opencloud-compose`, Releases `opencloud-eu/opencloud` (7.2.3 vom 06.08.2026), rclone-WebDAV-Doku. Was sich nur aus den Compose-Dateien selbst ergibt (Images, Realm-Datei, LDAP-Seed, CSP), gleicht Claude Code in **Teil 0** gegen das Upstream-Repo ab und trägt es ein. Nach jedem Block die Erwartungswerte mit den echten Ausgaben abgleichen (Ergebnisprotokoll am Blockende).

> **Vorgeschichte.** Im Juni 2026 war OpenCloud als „Raw Manifests, decomposedS3 auf MinIO-on-QNAP" geplant und an zwei Voraussetzungen gebunden (Homepage Block B, MinIO). Dieses Rezept ersetzt die Architekturnotiz: MinIO ist als Community-Edition inzwischen archiviert, OpenCloud speichert seit 2.0 standardmäßig per PosixFS — die MinIO-Voraussetzung entfällt (Architekturentscheidung 1).

---

## Inhalt

- **Zweck** · **Abgleich mit AFFiNE** · **Arbeitsweise für Claude Code** · **Blockplan** · **Voraussetzungen** · **Hintergrund**
- **Architekturentscheidungen 1–8** (Speicher · Zugang ohne Access · Identität · Konfiguration · Topologie · Migration · Backup · Systemmails)
- **Repository-Struktur**
- **Teil 0** — Vorab-Checks und Upstream-Abgleich *(Claude Code)*
- **Block A** — Secrets *(Rico)*
- **Block B** — HTTPS am Gateway, LAN-Direktweg *(Claude Code, ohne HALT)*
- **Block C** — Identität: Keycloak-Datenbank, Keycloak *(1 HALT)*
- **Block D** — OpenCloud-Kern und Web-Office *(1 HALT)*
- **Block E** — Öffentlicher Zugang und Apps *(1 HALT)*
- **Block F** — Migration I: Vorbereitung und Kopie *(1 HALT)*
- **Block G** — Migration II: Abschluss und Inhaltsprüfung *(ohne HALT)*
- **Block H** — Backup *(1 HALT)*
- **Block I** — Umstieg *(2 HALTs)*
- **Block J** — Dropbox-Ablösung (Entscheidungstor) *(Rico)*
- **Block K** — Volltextsuche mit Tika *(nach der Migration, ohne HALT)*
- **Teil L** — Betrieb: Updates und Rückweg
- **Definition of Done** · **Bewusst zurückgestellt** · **Changelog**

---

## Zweck

1. OpenCloud läuft unter `https://cloud.rm-it.org`. Browser, OpenCloud-Desktop (macOS) und die Apps für iOS/Android melden sich über Keycloak an — mit Zwei-Faktor (TOTP), weil der Login der Apps im System-Browser stattfindet.
2. Im Heimnetz gehen alle Clients **direkt** auf das `pantheon-gateway` (gültiges Let's-Encrypt-Zertifikat), unterwegs über den Cloudflare-Tunnel. Gleiche URL überall.
3. Der Dropbox-Bestand liegt vollständig im persönlichen Space von Rico, geprüft per Dropbox-Inhalts-Hash gegen den Dateibaum auf dem Server.
4. Teilen mit Bandkollegen: öffentliche Links (Passwort per Default Pflicht) oder Gastkonten ohne eigenen Speicher. Gäste bekommen eine Einladungsmail von `noreply@rm-it.org`, setzen ihr Passwort selbst, melden sich einmal an (danach sind sie im Teilen-Dialog auffindbar) und können ihr Passwort selbst zurücksetzen.
5. Office-Dokumente im Browser (Collabora), Volltextsuche in Dokumenten (Tika, nach der Migration).
6. Backup: QNAP-Snapshots (vollständig, inkl. Metadaten) + nächtliche, verschlüsselte Off-site-Kopie auf die Storage Box; Keycloak-Datenbank im bestehenden Barman-Backup.
7. Updates ausschließlich über Renovate-Pull-Requests und Flux.
8. Dropbox ist abgelöst: Desktop-App deinstalliert, Abo gekündigt — erst nach einem Entscheidungstor (Block J).

---

## Abgleich mit AFFiNE — was übernommen wird, was bewusst anders ist

| Thema | AFFiNE 1.5.2 | OpenCloud 1.1 | Warum |
|---|---|---|---|
| Rollen Rico / Claude Code | [Rico] / [Claude Code] pro Teil | **Blöcke** mit ⏸ HALT, Claude Code arbeitet bis zum nächsten HALT durch | Wunsch: nur unterbrechen, wenn Eingreifen nötig ist |
| Secrets | Rico im eigenen Terminal; Subshell, `kubectl create secret … --dry-run=client`, `sops` (AFFiNE G.4) | übernommen (Block A); weitere Secrets genau dort, wo sie entstehen (F, H) | Sonderzeichen sicher maskiert, Klartext nie in Claude-Sitzungen |
| Systemmails | IONOS-Postfach `noreply@rm-it.org`, `smtp.ionos.de:587`, STARTTLS, Secret `affine-smtp` | **dasselbe Postfach**, eigenes Secret `opencloud-smtp` für Keycloak und OpenCloud | Ein Absender für alle Apps; IONOS kennt keine App-Tokens, ein Postfach-Passwort (Architekturentscheidung 8) |
| Flux | Eine Kustomization pro App, Schalter erst am Ende | `apps-opencloud` entsteht **früh** (Block C) und wächst blockweise | Schichtweise live verifizieren: Identität → Kern → Öffentlich |
| Datenbank | Eigene DB in `pantheon-pg` | übernommen — nur für Keycloak | OpenCloud selbst hat keine SQL-Datenbank |
| Einmal-Initialisierung | Migration als initContainer | `opencloud init` als initContainer, idempotent | Renovate-tauglich, kein unveränderlicher Job |
| Schlüsselmaterial | Selbst erzeugt, SOPS in Git | **von OpenCloud selbst erzeugt**, liegt auf dem Config-PVC, Sicherung verschlüsselt off-site | Liste der internen Secrets ändert sich zwischen Versionen (Architekturentscheidung 4) |
| Zugang von außen | Access per Bypass gelockert (04.11.2026), Schutz durch App-Login | **kein Access**, Absicherung in Keycloak (Zwei-Faktor, Brute-Force-Schutz) | Native Apps scheitern am Access-Gate; bei 2 TB persönlicher Daten braucht es mehr als ein App-Passwort |
| Admin-Risiko | Erster Besucher von `/admin` wird Admin → Access vor DNS | Konten nur aus Keycloak, Registrierung aus, **Demo-Konten entfernt** vor DNS | Gleiches Prinzip: Gate erst schließen, dann veröffentlichen |
| Agenten-Befehle | `rollout status --timeout`, `kubectl run -i` | übernommen; zusätzlich `curl --resolve` statt DNS-Abhängigkeit | Prüfungen funktionieren vor und nach DNS-Änderungen |
| Renovate | `packageRule` nur `X.Y.Z` | übernommen für OpenCloud, Keycloak, Collabora, Tika | Wandernde Tags (`rolling`, `latest`) ausgeschlossen |
| Prüfungen ohne `exec` | `kubectl get --raw …/services/…/proxy/…` | übernommen, wo möglich | `kubectl exec`/`run` verlangen in `.claude/settings.json` eine Freigabe |
| Route-Timeout | Erst bei Symptom | **vorsorglich `0s`** für OpenCloud und Collabora | Große Downloads und WebSocket-Sitzungen sind hier sicherer Normalfall, kein Verdacht |

---

## Arbeitsweise für Claude Code (gilt für alle Blöcke)

Es gelten die Regeln aus `CLAUDE.md` im Repo (Rollen, harte Regeln, Konventionen, Commits). Dieses Rezept ergänzt sie nur.

**Startprompt je Block** (in Claude Code, Repo `~/k8s-cluster`):

```text
Lies docs/rezepte/rezept-opencloud-pantheon.md: den Abschnitt „Arbeitsweise für
Claude Code" und Block X. Führe Block X vollständig aus. Halte nur an ⏸ HALT-Punkten
oder bei einer STOPP-Bedingung an. Trage die Ist-Werte ins Ergebnisprotokoll von
Block X ein, setze im Blockplan ✅ und Datum, und schließe mit einem Abschlussbericht.
```

(`X` durch den Buchstaben des Blocks ersetzen. Der Startprompt für Teil 0 steht in Teil 0.)

Claude Code trägt die Ist-Werte direkt in die Rezeptdatei ein und committet sie mit dem letzten Commit des Blocks (`docs(opencloud): …`).

**Regeln:**

1. **Reihenfolge.** Blöcke strikt nacheinander. Jeder Block beginnt mit einer **Eingangsprüfung**; schlägt sie fehl → STOPP.
2. **⏸ HALT.** Claude Code hält an, fasst zusammen, was erledigt ist, nennt Rico die Aufgaben aus dem HALT-Kasten wörtlich (mit kopierfertigen Befehlsblöcken) und wartet auf den dort genannten **Fortsetzungssatz**. Nicht vorgreifen, nichts „schon mal vorbereiten", was Cluster-Zustand ändert.
3. **STOPP-Bedingungen.** Weicht eine Ausgabe von der Erwartung ab: anhalten, Abweichung und Hypothese berichten, Vorschlag machen (CLAUDE.md, Regel 6). Erlaubt sind nur lesende Diagnosebefehle. Keine Reparatur außerhalb des Rezepts.
4. **Secrets** (CLAUDE.md, Regel 2). Kein `sops`, keine Datei mit `kind: Secret` anlegen oder ändern, kein `kubectl get secret`, kein `env`/`printenv` in Pods. Prüfung nur über `grep 'ENC\['`. Wo eine Prüfung im Pod ein Secret als Variable nutzt (C.4/4, C.6), wird der Wert nie ausgegeben, nur eine Zahl.
5. **`cloudflared`** ist für Claude Code gesperrt. DNS-Routen über den Tunnel legt Rico an (E.2).
6. **GitOps.** Clusteränderungen nur per Commit. Imperativ erlaubt sind: `flux reconcile`, `kubectl create job --from=cronjob/…`, Wegwerf-Pods mit `kubectl run --rm`, lesende `kubectl exec`-Befehle. `create`, `run`, `exec` verlangen eine Freigabe in `.claude/settings.json` — das ist ein Klick, kein HALT.
7. **Kein Endloswarten.** Kein `-w`, kein `logs -f`. Stattdessen `kubectl rollout status --timeout=…`, `kubectl wait --for=… --timeout=…`.
8. **Vor jedem Commit:** `kubectl kustomize <verzeichnis> > /dev/null && echo BUILD_OK` für jedes berührte Kustomize-Verzeichnis, und `grep -rn '__[A-Z_]*__' apps/pantheon/opencloud/ infrastructure/controllers/networking/certificates/` muss **leer** sein (offene Platzhalter → STOPP).
9. **Commit und Push** (CLAUDE.md, Abschnitt Commits): nur die Dateien des Schritts stagen, Rico Message und `git show --stat HEAD` zeigen, nach Freigabe `git pull --rebase && git push`.
10. **Abschlussbericht** je Block: geänderte Dateien, Commits, Prüfergebnisse als *Ist vs. Erwartung*, Abweichungen, offene Punkte.

**Platzhalter.** Werte, die erst Teil 0 ermittelt, stehen als `__NAME__` im Rezept (z. B. `__KEYCLOAK_TAG__`). Claude Code ersetzt sie beim Schreiben der Dateien durch die Ergebnisse aus `apps/pantheon/opencloud/UPSTREAM.md`.

---

## Blockplan

| Block | Inhalt | Rico aktiv | Claude Code | HALTs | Wirkung im Cluster |
|---|---|---|---|---|---|
| 0 ✅ 16.11.2026 (0.6 ✅ 19.11.2026, Time Machine ✅ 20.11.2026) | Rezept ins Repo, Vorab-Checks, Upstream-Abgleich, Versionen; **0.6 Speicher freiräumen** | 5 Min (Eingaben) + 0.6: ~1 h aktiv, spätestens vor Block F | ~25 Min | 0 | keine (0.6: nur QNAP) |
| A ✅ 16.11.2026 | Cloudflare-Token, alle Grund-Secrets inkl. SMTP | ~15 Min | Prüfung `ENC[` | — | keine |
| B ✅ 16.11.2026 | Wildcard-Zertifikat, HTTPS-Listener am Gateway | — | ~30 Min | 0 | HTTPS im LAN für `*.rm-it.org` |
| C ✅ 17.11.2026 | Keycloak-DB, Keycloak mit SMTP, Routen | ~15 Min | ~40 Min | 1 | Identität läuft (LAN), Keycloak sendet Mails |
| D ✅ 18.11.2026 | OpenCloud mit Mail-Benachrichtigungen, WOPI, Collabora, Routen, Renovate | ~10 Min | ~40 Min | 1 | OpenCloud im LAN nutzbar |
| E ✅ 20.11.2026 | Sicherheits-Gate, DNS-Routen, externe Prüfungen, Geräte | ~20 Min | ~20 Min | 2 | von außen + Apps |
| F ✅ 23.11.2026 | Dropbox-Zugang, Testkopie, Vorbefüllung aus PrivateCloud (F.4a), Vollkopie | ~20 Min | ~30 Min + Laufzeit (Tage) | 1 | Kopie läuft im Hintergrund |
| G ✅ 30.11.2026 (⏸ 24.–29.11.2026 wegen gekippter Bits, G.4b) | Delta-Lauf, Hash-Prüfung, Reparatur, Bericht | — | ~30 Min + Prüfläufe (Stunden) | 0 | — |
| H ✅ 03.12.2026 | Off-site-Ziel, QNAP-Snapshots, Backup als Sidecar, Restore-Probe | ~20 Min | ~40 Min + Erstlauf (Tage) | 1 | Backup aktiv |
| I ✅ 25.12.2026 | Dropbox einfrieren, Schlusskopie, Geräte umstellen, Freigaben | 30–60 Min | ~15 Min | 2 | Dropbox ruht |
| J | Entscheidungstor, Dropbox-App deinstallieren, Abo kündigen, Aufräumen | ~20 Min | ~10 Min | — | Migrationsreste entfernt |
| K ✅ 26.12.2026 | Tika (Volltextsuche), Nachindizierung | — | ~30 Min | 0 | Suche in Dokumentinhalten |

**Ricos aktive Zeit gesamt:** ≈ 3 h, verteilt auf zehn kurze Eingriffe. Lange Laufzeiten (Kopie, erster Off-site-Lauf) brauchen keine Anwesenheit.

> **Laufzeiten bei 1,5–3 TB.** Die Vollkopie (F) hängt an der Download-Bandbreite des Anschlusses, der erste Off-site-Lauf (H) an der Upload-Bandbreite. Faustregel: 100 Mbit/s ≈ 1 TB pro Tag. Bei 2 TB und 250 Mbit/s Download ≈ 1 Tag Kopie; bei 40 Mbit/s Upload ≈ 5 Tage Off-site-Erstlauf. Teil 0 rechnet das mit den echten Werten aus.

> **⚠️ Stolperstein 15 — Wartungsfenster während langer Läufe.** Während Vollkopie (F/G) und erstem Off-site-Lauf (H) keine Talos-/Node-Wartung einplanen. Ein Node-Drain beendet den Job-Pod; beide Läufe sind wiederaufsetzbar, verlieren aber Stunden. Vor dem nächsten Wartungsfenster prüfen: `kubectl get jobs -n opencloud`. Seit 1.5 läuft das Off-site-Backup als Sidecar im OpenCloud-Pod (H.3): Vor einer Wartung den Schalter auf `aus` setzen oder prüfen, dass kein Lauf aktiv ist (`kubectl logs -n opencloud deploy/opencloud -c offsite --tail=3`).

---

## Voraussetzungen

| Voraussetzung | Herkunft |
|---|---|
| Flux CD, SOPS/age, `apps/pantheon/<name>/`, eine Flux-Kustomization pro App | Phase 4, AFFiNE 1.1 Teil 0.4 |
| StorageClass `qnap-iscsi` (ext4, RWO) | Phase 5 |
| `pantheon-pg` (PG 18, CNPG 1.30), Barman-Plugin, WAL-Archiving `OK` | Phase 5.5, `rezept-cnpg-backup-pantheon.md` |
| `pantheon-gateway` (Cilium Gateway API v1.6.1), LB-IP `192.168.178.224`, Listener `http` | AP 6.0; Manifest `infrastructure/controllers/networking/pantheon-gateway.yaml`, Flux `infrastructure-networking` |
| cert-manager v1.20.x im Cluster | Flux `infrastructure-cert-manager`, `infrastructure/controllers/cert-manager/` |
| `cloudflared`-Tunnel `pantheon-apps`, Catch-all auf `http://cilium-gateway-pantheon-gateway.default.svc.cluster.local:80` | `infrastructure/controllers/networking/cloudflared/configmap.yaml` |
| AdGuard Home (CT 103) als DNS im LAN | Proxmox-Management-Plane |
| Hetzner Storage Box BX21 (`u620152`, laut Tarif 5 TB) | `rezept-paperless-ngx-pantheon.md`, Teil E.6 |
| **IONOS-Postfach `noreply@rm-it.org`** (Mail Basic), SMTP `smtp.ionos.de:587` STARTTLS, Weiterleitung an Ricos private Adresse; SPF/DKIM/DMARC in der Cloudflare-Zone | `docs/rezepte/rezept-affine-pantheon.md`, ADR 5 und Teil G (live seit 13.11.2026) |
| Lokal auf dem Mac: `kubectl`, `flux`, `sops`, `cloudflared` (eingeloggt), `rclone` (`brew install rclone`), `openssl`, `jq`, `dig` | — |
| Claude Code in VS Code mit `CLAUDE.md` und `.claude/settings.json` | Repo |

**Offizielle Dokumentation:**
- [OpenCloud — Keycloak Integration](https://docs.opencloud.eu/docs/admin/configuration/authentication-and-user-management/keycloak)
- [OpenCloud — External OpenID Connect Identity Provider](https://docs.opencloud.eu/docs/admin/configuration/authentication-and-user-management/external-idp)
- [OpenCloud — PosixFS Storage Driver](https://docs.opencloud.eu/docs/admin/configuration/storage/storage-posix)
- [OpenCloud — Backup](https://docs.opencloud.eu/docs/admin/maintenance/backup)
- [OpenCloud — App Tokens](https://docs.opencloud.eu/docs/user/admin/app-tokens)
- [OpenCloud — Public Links: Password Enforcement](https://docs.opencloud.eu/docs/admin/configuration/link-password-policy)
- [OpenCloud — Mail-Benachrichtigungen](https://docs.opencloud.eu/docs/admin/configuration/mail-notifications) · [Notifications — Umgebungsvariablen](https://docs.opencloud.eu/docs/next/dev/server/services/notifications/environment-variables)
- [Keycloak — Server Administration: E-Mail-Einstellungen eines Realms](https://www.keycloak.org/docs/latest/server_admin/#_email)
- [opencloud-compose (Verdrahtungs-Blaupause)](https://github.com/opencloud-eu/opencloud-compose)
- [rclone — Dropbox](https://rclone.org/dropbox/) · [rclone — WebDAV](https://rclone.org/webdav/) · [rclone — crypt](https://rclone.org/crypt/)

---

## Hintergrund — was OpenCloud braucht

| Komponente | Rolle | In Pantheon |
|---|---|---|
| `opencloudeu/opencloud` | Server, Web-Client, WebDAV, Graph-API, TUS-Uploads — Port 9200. Läuft als UID 1000. | Deployment `opencloud`, eine Replica |
| `opencloud collaboration` | WOPI-Server zwischen OpenCloud und Collabora | **Dienst im OpenCloud-Prozess** (`OC_ADD_RUN_SERVICES`), erreichbar unter `https://cloud.rm-it.org/wopi` (Architekturentscheidung 5) |
| Collabora Online (CODE) | Office im Browser — Port 9980 | Deployment `collabora`, zustandslos |
| Keycloak | OIDC-Provider, Zwei-Faktor, Brute-Force-Schutz | Deployment `keycloak`, DB `keycloak` in `pantheon-pg` |
| Eingebautes Verzeichnis `idm` | OpenCloud-Konten und -Gruppen; Konten entstehen bei der ersten Anmeldung aus Keycloak (Autoprovisioning) | Dienst im OpenCloud-Prozess, Datei `idm/idm.boltdb` auf PVC `opencloud-data` (Architekturentscheidung 3) |
| Apache Tika | Textextraktion für die Volltextsuche — Port 9998 | Deployment `tika`, zustandslos, erst Block K (nach der Migration) |
| SMTP (extern) | Systemmails von Keycloak und OpenCloud | IONOS `smtp.ionos.de:587`, Postfach `noreply@rm-it.org` (Architekturentscheidung 8) |

| Pfad im Container | Inhalt | Storage |
|---|---|---|
| `/etc/opencloud/opencloud.yaml` | Von `opencloud init` erzeugte interne Secrets und IDs | PVC `opencloud-config` (1 Gi) |
| `/etc/opencloud/csp.yaml` u. a. | Angepasste Konfigurationsdateien aus Upstream | ConfigMap (Git) |
| `/var/lib/opencloud/storage/users/…` | **Die Dateien selbst**, als lesbarer Ordnerbaum (PosixFS), Metadaten in Extended Attributes | PVC `opencloud-data` (`__DATA_SIZE__`) |
| `/var/lib/opencloud/…` (übrige) | NATS-KV (ID-Cache), Suchindex, Thumbnails | PVC `opencloud-data` |
| `/var/lib/opencloud/idm/idm.boltdb` | OpenCloud-Konten und -Gruppen (eingebautes Verzeichnis) | PVC `opencloud-data`; Keycloak-Konten, Passwörter, OTP, Clients, Sessions in DB `keycloak` |

> **Merksatz:** Es gibt keine Datenbank, die einen Index über die Dateien führt — der Dateibaum *ist* die Wahrheit. Darum: niemals am laufenden OpenCloud vorbei im Dateibaum schreiben (lesen ist erlaubt).

---

## Architekturentscheidung 1: PosixFS auf einem `qnap-iscsi`-PVC statt decomposedS3 auf MinIO

> **Problemstellung.** Die Juni-Planung sah Blobs in S3 (MinIO-on-QNAP) und Metadaten im decomposedFS vor. MinIO hat 2025 erst die Konsole aus der Community-Edition entfernt, im Oktober 2025 die Veröffentlichung von Images eingestellt und das Repository 2026 archiviert. Gleichzeitig ist in OpenCloud seit Version 2.0 **PosixFS** der Standard-Speichertreiber.
>
> **Entscheidung: PosixFS (nicht-kollaborativer Modus) auf einem `qnap-iscsi`-PVC.**
> - Keine zusätzliche Komponente, keine offene Voraussetzung — OpenCloud kann sofort starten.
> - Die Dateien liegen als **lesbarer Ordnerbaum** auf dem Volume. Backup und Notfall-Restore werden dadurch einfach; selbst eine Kopie ohne Metadaten ist noch ein vollständiger Dateibestand (OpenCloud nimmt neue Dateien beim Start per „Assimilation" auf).
> - Die Migrationsprüfung kann direkt gegen diesen Baum rechnen (Architekturentscheidung 6).
>
> **Konsequenzen:** RWO → genau eine Replica, Strategie `Recreate`. Beim Start durchläuft PosixFS den ganzen Baum, um Caches aufzuwärmen — bei 2 TB dauert ein Neustart deutlich länger als bei AFFiNE (großzügige `startupProbe`, Stolperstein 7). `fsGroupChangePolicy: OnRootMismatch` ist Pflicht, sonst läuft bei jedem Pod-Start ein rekursives `chown` über alle Dateien.
>
> **Verworfene Alternativen:**
> - *decomposedS3 + MinIO-on-QNAP:* MinIO-Community ist archiviert, ohne offizielle Images — widerspricht der Renovate-/Patch-Strategie.
> - *decomposedS3 + Garage/SeaweedFS/RustFS:* neue, selbst zu betreibende Komponente nur für diesen Workload — „kein spekulatives Tooling".
> - *Hetzner Object Storage als Blob-Speicher:* jeder Dateizugriff über das Internet, laufende Traffic-Abhängigkeit, Daten nicht mehr im Haus.
> - *decomposedFS auf dem PVC:* funktioniert, aber technischer Ordnerbaum ohne Bedeutung für Menschen — verliert den Backup- und Prüfvorteil.

## Architekturentscheidung 2: Öffentlich ohne Cloudflare Access — Absicherung in Keycloak

> **Problemstellung.** Bei Paperless und AFFiNE schützt Cloudflare Access (E-Mail-OTP) die App. Die OpenCloud-Apps (Desktop, iOS, Android) haben keine Browser-Session für das Access-Cookie und können keine Service-Token-Header senden — sie scheitern am Gate. Öffentliche Links für Bandkollegen müssen ohne jedes Konto erreichbar sein.
>
> **Entscheidung: Kein Access für die OpenCloud-Hostnamen. Die Sicherheit liegt im Identity Provider und in der Route.**
> 1. **Keycloak** als einziger Login-Weg: Registrierung aus, Brute-Force-Erkennung an, **TOTP** für Rico (funktioniert mit den Apps, weil deren Login im System-Browser läuft).
> 2. **Demo-Konten und Demo-Gruppen aus der Upstream-Realm-Datei entfernt**, bevor irgendetwas öffentlich wird; OpenCloud legt kein eigenes Admin-Konto an (Stolperstein 1).
> 3. **Admin-Konsole von Keycloak nicht öffentlich:** Die öffentliche Route lässt nur `/realms/openCloud` und `/resources` durch — der `master`-Realm (Admin-Login) ist von außen nicht erreichbar. Administration läuft über `keycloak-admin.rm-it.org`, das nur am **HTTPS-Listener** hängt; der Tunnel liefert ausschließlich an den HTTP-Listener.
> 4. **Öffentliche Links** behalten den OpenCloud-Default: Passwort ist Pflicht.
> 5. **App-Tokens** (für die rclone-Migration) immer mit Ablaufdatum — sie werden bei einer Sperre in Keycloak **nicht** ungültig (Stolperstein 14).
> 6. **Keine Passwörter über Dritte:** Gäste setzen ihr Passwort über einen Einladungslink per Mail selbst (Architekturentscheidung 8); Rico kennt Gast-Passwörter nie.
>
> **Verworfene Alternativen:**
> - *Access mit Bypass-Policies für App-Pfade* (`/remote.php`, `/dav`, `/ocs`, `/data`, `/.well-known`, …): genau die Endpunkte, die man schützen wollte, wären trotzdem offen — nur unübersichtlicher.
> - *Nur über Tailscale/VPN:* Bandkollegen und öffentliche Links scheiden aus.
> - *Access-Service-Token:* Die Apps können keine eigenen Header senden.

## Architekturentscheidung 3: Keycloak mit Autoprovisioning in das eingebaute Verzeichnis (seit 1.2)

> **Problemstellung.** OpenCloud bringt einen eingebauten IdP mit. Keycloak war im Juni bereits als Portfolio-Bestandteil gesetzt; jetzt kommt ein funktionaler Grund hinzu: Ohne Access ist der IdP die einzige Hürde. Version 1.1 sah Keycloak mit OpenLDAP als gemeinsamem Verzeichnis vor (Upstream `idm/ldap-keycloak.yml`). Teil 0 hat am 16.11.2026 ergeben: Upstream nutzt dafür `bitnamilegacy/openldap:2.6`, seit 19.08.2025 ohne Updates. Ein gepflegter Ersatz fehlt (`osixia/openldap` seit 2021 nur Vorab-Tags, `quay.io/389ds/dirsrv` seit Juni 2025 ohne Push). Auch Upstreams Autoprovisioning-Variante `idm/external-idp.yml` hängt an diesem Image.
>
> **Entscheidung (Rico, 16.11.2026): Keycloak hält die Konten; OpenCloud legt sie bei der ersten Anmeldung in seinem eingebauten Verzeichnis `idm` an (Autoprovisioning). Kein externes LDAP.**
> - Keycloak authentifiziert (Passwort, TOTP, Brute-Force-Schutz, Einladung, Passwort vergessen) und liefert `sub`, Name, E-Mail und die Realm-Rollen im Token.
> - OpenCloud übernimmt Name und E-Mail bei jeder Anmeldung und ordnet die Rolle aus dem Claim `roles` zu: `opencloudAdmin` → admin, `opencloudSpaceAdmin` → spaceadmin, `opencloudUser` → user, `opencloudGuest` → user-light.
> - Realm-Datei aus Upstream `config/keycloak/opencloud-realm-autoprovisioning.dist.json` (Clients für Web, Desktop, iOS, Android, Rollen, Mapper), bereinigt in C.3.2.
> - Keycloak-Datenbank in `pantheon-pg` (Barman-gesichert). Keycloak bleibt **im** Cluster, weil es nur Apps dient und nichts zum Booten oder Reparieren des Clusters braucht.
>
> **Belegt am 7.2.5-Quelltext** (`UPSTREAM.md`): Graph schreibt per Default in `idm` (`ldap://localhost:9236`, Schreiben erlaubt) — Voraussetzung für `PROXY_AUTOPROVISION_ACCOUNTS`; bei leerem `OC_ADMIN_USER_ID` legt `idm` kein Admin-Konto an; der Proxy aktualisiert Anzeigename und E-Mail beim Login. Upstream liefert diese Kombination nicht als fertige Compose-Datei → D.9/D.10 prüfen sie mit `rico` und `testgast` live, **bevor** migriert wird.
>
> **Konsequenzen:**
> - Ein Konto existiert in OpenCloud erst nach der ersten Anmeldung. Mit einer Person teilen geht erst danach (Stolperstein 27).
> - Entfernen in zwei Schritten: in Keycloak sperren/löschen **und** in OpenCloud löschen (Stolperstein 28).
> - `idm/idm.boltdb` ordnet Keycloak-`sub` den internen OpenCloud-IDs zu. Ginge sie verloren, entstünden beim nächsten Login neue Konten, die persönlichen Spaces wären verwaist. Sie liegt auf `opencloud-data` und ist von QNAP-Snapshots und Off-site-Kopie erfasst (Block H); Wiederherstellung immer zusammen mit dem Config-PVC.
>
> **Verworfene Alternativen:**
> - *Keycloak + OpenLDAP, Shared User Directory (Version 1.1):* einziges Upstream-Image `bitnamilegacy` ohne Updates — widerspricht der Renovate-Strategie (Stolperstein 6).
> - *Upstream `idm/external-idp.yml` wörtlich:* dasselbe Image.
> - *OpenLDAP-Image selbst bauen:* eigener Build und eigenes Patchen — kein spekulatives Tooling.
> - *Eingebauter IdP statt Keycloak:* weniger Komponenten — aber ein späterer Wechsel des IdP ändert die Benutzer-IDs. Diese Entscheidung muss **vor** der Migration von 2 TB fallen, nicht danach.

## Architekturentscheidung 4: Interne Secrets erzeugt OpenCloud selbst — einmaliges `opencloud init`

> **Problemstellung.** OpenCloud braucht rund zwei Dutzend interne Secrets und IDs (JWT-, Transfer-, Machine-Auth-Secrets, System-User-ID, Mount-IDs, seit 7.0 zusätzlich ein Service-Account für den Sharing-Dienst). `opencloud init` erzeugt sie in `/etc/opencloud/opencloud.yaml`.
>
> **Entscheidung: initContainer führt `opencloud init` genau einmal aus — nur wenn `opencloud.yaml` fehlt — und schreibt auf das Config-PVC.** Die Werte entstehen im Cluster, berühren weder Git noch eine Claude-Sitzung. Gesichert wird das Config-PVC über die verschlüsselte Off-site-Kopie und QNAP-Snapshots (Block H).
>
> **Verworfene Alternative — alle Secrets als SOPS-Env-Variablen** (Muster einiger Community-Charts): Die Liste ist versionsabhängig; ein Upgrade wie 7.0 (neuer Service-Account) bricht still, wenn ein Eintrag fehlt. AFFiNE hatte genau **einen** Schlüssel — dort war Git die bessere Wahl, hier nicht.

## Architekturentscheidung 5: Topologie — WOPI im OpenCloud-Prozess, HTTPS am Gateway, Server-zu-Server über `hostAliases`

> **Problemstellung.** (a) Der WOPI-Dienst `collaboration` braucht dieselbe `opencloud.yaml` und den NATS-Registry-Dienst von OpenCloud; das Config-PVC ist RWO. (b) OpenCloud, Collabora und WOPI rufen sich gegenseitig über ihre **öffentlichen** URLs auf (OIDC-Discovery, WOPI-Callbacks). (c) Der Desktop-Client lädt beim ersten Sync den ganzen Bestand — über den Tunnel wären das Tage und ein Konflikt mit den Cloudflare-Nutzungsbedingungen für große Dateien.
>
> **Entscheidung:**
> 1. `collaboration` läuft als **zusätzlicher Dienst im OpenCloud-Prozess** (`OC_ADD_RUN_SERVICES=notifications,collaboration`, wie Upstream `weboffice/collabora.yml` seit 2026). Der WOPI-Endpunkt ist `https://cloud.rm-it.org/wopi` (Proxy-Route in 7.2.5 vorhanden) — kein eigener Hostname, kein zweiter Container, keine eigene NATS-Adresse. *(Seit 1.2, Entscheidung Rico 16.11.2026.)*
> 2. **Wildcard-Zertifikat `*.rm-it.org`** per cert-manager (DNS-01 über Cloudflare) und ein **HTTPS-Listener** am `pantheon-gateway` (Block B). Im LAN löst AdGuard die OpenCloud-Hostnamen direkt auf die Gateway-IP auf.
> 3. Pods erreichen die öffentlichen Hostnamen über `hostAliases` → Gateway-IP, also ohne Umweg über das Internet.
>
> **Nebeneffekt:** Damit ist auch die seit Juni offene Lücke „Gateway-TLS im LAN" für alle `*.rm-it.org`-Routen geschlossen.
>
> **Verworfene Alternativen:** *collaboration als zweiter Container mit eigenem Hostnamen `wopi.rm-it.org`* (Version 1.1: ein Hostname, eine Route, ein Service und eine Startreihenfolge mehr; Upstream ist davon abgerückt); *collaboration als eigenes Deployment* (bräuchte `podAffinity` aufs RWO-Volume und eine eigene NATS-Adresse); *Server-zu-Server über Cloudflare* (Internet-Abhängigkeit für interne Aufrufe); *nur Tunnel* (siehe (c)).

## Architekturentscheidung 6: Migration im Cluster — rclone von der Dropbox-API direkt in OpenCloud

> **Problemstellung.** 1,5–3 TB sollen von Dropbox nach OpenCloud, vollständig und nachweisbar. Der Mac soll dafür nicht tagelang laufen müssen, und „Nur online"-Dateien liegen dort ohnehin nicht lokal.
>
> **Entscheidung:**
> - **rclone-Job im Cluster** liest über die Dropbox-API und schreibt per **WebDAV** (Vendor `owncloud`, Authentifizierung mit OpenCloud-App-Token) über den **internen Service** in den persönlichen Space. Der Weg über die API stellt sicher, dass OpenCloud jede Datei regulär verarbeitet.
> - Die Jobs sind **suspendierte CronJobs** in Git und werden per `kubectl create job --from=cronjob/…` ausgelöst (Paperless-Muster E.6.5) — deklarativ, ohne unveränderliche Job-Manifeste.
> - **Prüfung per Dropbox-Inhalts-Hash:** Dropbox und WebDAV haben keinen gemeinsamen Hash. rclone kann den Dropbox-Hash aber für lokale Dateien berechnen — ein Prüf-Job hängt das Daten-PVC **lesend** ein und vergleicht jede Datei gegen Dropbox, ohne den Bestand ein zweites Mal herunterzuladen.
>
> **Verworfene Alternativen:**
> - *Upload vom Mac über den Desktop-Client:* Mac muss tagelang laufen; „Nur online"-Dateien fehlen lokal.
> - *Direkt in den PosixFS-Baum kopieren + Assimilation:* schnell und laut Doku unterstützt, aber OpenCloud müsste zum Einhängen gestoppt werden und es ist ein Eingriff am Dateibaum vorbei. **Fallback**, falls der WebDAV-Weg zu langsam oder fehlerhaft ist.
> - *Vendor `infinitescale` (TUS-Chunking):* für den internen Weg unnötig; bei großen Dateien mit PosixFS gab es in 7.0 einen gemeldeten Fehler beim Abschluss von TUS-Uploads (Stolperstein 19). Einfaches PUT ist hier robuster.

## Architekturentscheidung 7: Backup in drei Schichten

> **Problemstellung.** Ohne Dropbox gibt es keine zweite Kopie mehr. Die OpenCloud-Doku empfiehlt Snapshots oder eine Backup-Software und — für strenge Konsistenz — das Stoppen der Instanz.
>
> **Entscheidung:**
>
> | Schicht | Was | Wiederherstellung |
> |---|---|---|
> | 1. QNAP-Snapshots (täglich, 14 Tage) | LUNs von `opencloud-data` (inkl. `idm`) und `opencloud-config` | Vollständig inkl. Extended Attributes, Freigaben, Versionen |
> | 2. Off-site, nächtlich, **rclone crypt** → Storage Box (eigener Sub-Account), seit 1.5 als Sidecar im OpenCloud-Pod (H.3) | Dateibaum inkl. `idm/idm.boltdb`, Config-PVC; geänderte/gelöschte Dateien 30 Tage im Archiv (`--backup-dir`) | Dateien vollständig; Freigaben/Versionen gehen verloren (Restore = Assimilation in frische Instanz) |
> | 3. Barman (bestehend) | DB `keycloak` | PITR wie bei AFFiNE |
>
> **Bewusst akzeptiert:** Beide Kopien sind *crash-konsistent* (kein Stopp der Instanz) — RPO 24 h. Für eine Ein-Personen-Dateiablage vertretbar; eine nachts geänderte Datei ist im Zweifel in der nächsten Nacht konsistent.
>
> **Warum verschlüsselt?** Persönliche Daten (1,5–3 TB) bei einem Dritten, plus die internen OpenCloud-Secrets aus dem Config-PVC. Die beiden crypt-Passwörter liegen zusätzlich **außerhalb von Pantheon und außerhalb von OpenCloud** sicher verwahrt — ohne sie ist die Off-site-Kopie wertlos.

## Architekturentscheidung 8: Systemmails über das IONOS-Postfach `noreply@rm-it.org`

> **Problemstellung.** Ohne Mail kann Keycloak weder „Passwort vergessen" noch Einladungen verschicken; Rico müsste Gast-Passwörter selbst vergeben und auf einem zweiten Weg übermitteln. OpenCloud könnte nicht über neue Freigaben benachrichtigen. Für AFFiNE ist seit 13.11.2026 ein Absender live: IONOS-Postfach `noreply@rm-it.org` (Mail Basic, im Domainvertrag enthalten), `smtp.ionos.de:587` mit STARTTLS, SPF/DKIM (`s1-ionos`)/DMARC in der Cloudflare-Zone, Antworten per Weiterleitung an Ricos private Adresse.
>
> **Entscheidung: Alle Systemmails von Keycloak und OpenCloud gehen über dasselbe Postfach als `noreply@rm-it.org`.**
> 1. **Keycloak** (Realm `openCloud`): SMTP steht im **Realm-Import** (`smtpServer`), das Passwort als Platzhalter `${SMTP_PASSWORD}`, das Keycloak beim Import aus der Umgebungsvariablen ersetzt. Absendername `Pantheon Cloud`. „Passwort vergessen" an, Einladungslinks (Aktions-E-Mail) 72 h gültig.
> 2. **OpenCloud**: Dienst `notifications` zusätzlich starten, `NOTIFICATIONS_SMTP_*` mit Absender `Pantheon Cloud <noreply@rm-it.org>`.
> 3. **Ein Secret `opencloud-smtp`** im Namespace `opencloud` (Schlüssel `smtp-password`) für beide. Das Postfach-Passwort steht damit in zwei SOPS-Secrets (`affine-smtp`, `opencloud-smtp`) — bei einer Passwortänderung beide erneuern (Stolperstein 24).
> 4. **Kein neuer DNS-Eintrag:** SPF, DKIM, DMARC und MX sind seit AFFiNE Teil G gesetzt. Block C prüft sie nur.
>
> **Konsequenz:** Gastkonten brauchen eine echte E-Mail-Adresse. Wechselt die Mail-Domain später zu einem anderen Anbieter, ändern sich nur Host, Port und die Secrets — in Keycloak über die Admin-Konsole (die Realm-Datei wirkt nur beim ersten Import, Stolperstein 3), in OpenCloud über das Deployment.
>
> **Verworfene Alternativen:**
> - *Kein SMTP, Passwörter von Hand:* Rico vergibt und übermittelt jedes Gast-Passwort; jede vergessene Anmeldung landet bei ihm.
> - *Eigenes Postfach je App (z. B. `cloud@rm-it.org`):* zweites Postfach, zweites Passwort, kein Mehrwert — der Absender soll einheitlich `noreply@` sein.
> - *Versanddienst oder eigener Mailserver:* zusätzlicher Anbieter bzw. Betriebsaufwand; das IONOS-Postfach ist bezahlt und zustellbar.

---

## Repository-Struktur

```text
clusters/pantheon/
├── infrastructure-certificates.yaml        ← Flux-Kustomization (Block B)
└── apps-opencloud.yaml                     ← Flux-Kustomization (Block C)

infrastructure/controllers/networking/
├── pantheon-gateway.yaml                   ← + HTTPS-Listener (Block B)
└── certificates/
    ├── kustomization.yaml
    ├── cloudflare-api-token-secret.yaml    ← SOPS, von Rico (Block A)
    ├── clusterissuer-letsencrypt-dns.yaml
    └── certificate-wildcard-rm-it-org.yaml

infrastructure/controllers/databases/pantheon-pg/
├── keycloak-db-role-secret.yaml            ← SOPS, von Rico (Block A)
├── keycloak-role.yaml
├── keycloak-database.yaml
└── kustomization.yaml                      ← drei Einträge ergänzen

apps/pantheon/opencloud/
├── UPSTREAM.md                             ← Teil 0: Upstream-Commit, Versionen, Abweichungen
├── kustomization.yaml
├── namespace.yaml
├── opencloud-secret.yaml                   ← SOPS, von Rico (Block A)
├── opencloud-smtp-secret.yaml              ← SOPS, von Rico (Block A): IONOS-Postfach-Passwort
├── keycloak/        keycloak.yaml, opencloud-realm.json
├── opencloud/       pvc.yaml, deployment.yaml, service.yaml, config/*
├── collabora.yaml
├── tika.yaml                               ← Block K
├── httproutes.yaml
├── migration/       script.yaml, cronjobs.yaml  + opencloud-migration-secret.yaml (Rico, Block F)
└── backup/          script.yaml, cronjobs.yaml  + opencloud-offsite-secret.yaml (Rico, Block H)

docs/rezepte/rezept-opencloud-pantheon.md   ← dieses Rezept (Teil 0)
CLAUDE.md                                   ← „Laufendes Vorhaben" auf OpenCloud (Teil 0)
renovate.json                               ← packageRules (Block D, Block K)
```

---

# Teil 0 — Vorab-Checks und Upstream-Abgleich *(Claude Code)*

**Ziel:** Rezept ins Repo bringen, `CLAUDE.md` auf das neue Vorhaben umstellen, alle Werte, die das Rezept nicht sicher vorab kennen kann, aus Cluster und Upstream ermitteln und in `apps/pantheon/opencloud/UPSTREAM.md` festhalten. Keine Clusteränderung.

## 0.0 — Rezept ablegen und Eingaben *(Rico, 5 Min)*

**Rezept ins Repo** (Rico, eigenes Terminal — die Datei liegt nach dem Download in `~/Downloads`):

```bash
mkdir -p ~/k8s-cluster/docs/rezepte
mv ~/Downloads/rezept-opencloud-pantheon.md ~/k8s-cluster/docs/rezepte/
```

**Startprompt Teil 0** — in Claude Code einfügen und die Werte ausfüllen:

```text
Lies CLAUDE.md und docs/rezepte/rezept-opencloud-pantheon.md (Abschnitte
„Arbeitsweise für Claude Code" und „Teil 0"). Führe Teil 0 vollständig aus.
Meine Eingaben:
DROPBOX_GB=2200          (belegter Speicher laut dropbox.com → Einstellungen → Tarif)
QNAP_FREE_TB=6.0         (frei im Speicherpool laut QNAP → Speicher & Snapshots)
ACME_EMAIL=deine@adresse.example (Adresse für Ablaufwarnungen von Let's Encrypt)
DOWN_MBIT=250 UP_MBIT=40 (Anschluss laut Router oder Speedtest)
DROPBOX_APPS=keine       (Apps/Geräte, die Dropbox als Sync-Ziel nutzen, z. B.
                          Notiz-Apps, Scanner, Kamera-Upload; „keine", wenn unbekannt)
HOSTNAMEN=ok             (oder Abweichungen zur Tabelle in 0.0)
```

> Die Werte im Beispiel sind Platzhalter zum Überschreiben, nicht geprüft. `ACME_EMAIL` erhält nur Ablaufwarnungen von Let's Encrypt.

| Zweck | Hostname | Erreichbar |
|---|---|---|
| OpenCloud | `cloud.rm-it.org` | LAN + öffentlich |
| Keycloak (Login, Konto) | `keycloak.rm-it.org` | LAN + öffentlich, nur `/realms/openCloud`, `/resources` |
| Keycloak-Administration | `keycloak-admin.rm-it.org` | **nur LAN** (HTTPS-Listener, keine öffentliche DNS) |
| Collabora | `collabora.rm-it.org` | LAN + öffentlich |

> **⚠️ Stolperstein 18 — Hostnamen sind endgültig.** OIDC-Issuer, Client-Redirects und alle App-Konten hängen an diesen Namen. Später ändern heißt: Realm anpassen und jedes Gerät neu anmelden.

## 0.1 — Repo vorbereiten *(Claude Code)*

```bash
git status -sb && git pull --rebase
test -f docs/rezepte/rezept-opencloud-pantheon.md && echo REZEPT_OK
```

In `CLAUDE.md` den Abschnitt **„Laufendes Vorhaben"** ersetzen durch:

```markdown
## Laufendes Vorhaben

**OpenCloud** (Dateiablage statt Dropbox, Dropbox wird danach gekündigt): `docs/rezepte/rezept-opencloud-pantheon.md`. Der Stand steht im Blockplan des Rezepts. Blöcke laufen bis zum nächsten ⏸ HALT durch; Schritte für Rico mit kopierfertigem Block oder genauem Klickpfad übergeben. `cloudflared` führt nur Rico aus.

AFFiNE ist abgeschlossen (`docs/rezepte/rezept-affine-pantheon.md`); offen ist dort nur der erste Renovate-Pull-Request.
```

Dazu in der Repository-Karte die Zeile für `docs/rezepte/` unverändert lassen und unter „Harte Regeln" nichts ändern.

**Vorschlag an Rico (nicht selbst ändern):** Für die vielen lesenden Prüfungen dieses Rezepts würden folgende Einträge in `.claude/settings.json` unter `allow` Rückfragen sparen: `"Bash(kubectl wait *)"`, `"Bash(kubectl explain *)"`, `"Bash(dig *)"`, `"Bash(jq *)"`, `"Bash(git ls-remote *)"`, `"Bash(kubectl get --raw *)"`. Claude Code zeigt den Diff; Rico entscheidet. `curl` bleibt bewusst bei der Einzelfreigabe.

## 0.2 — Cluster-Zustand

Erwartungen aus dem Repo-Stand vom 16.11.2026 sind eingetragen; Claude Code bestätigt sie am lebenden Cluster.

```bash
# Gateway: IP und vorhandene Listener
kubectl get gateway -n default pantheon-gateway \
  -o jsonpath='{.status.addresses[*].value}{"\n"}{range .spec.listeners[*]}{.name} {.protocol} {.port} {.hostname}{"\n"}{end}'
# Erwartung: 192.168.178.224 und genau ein Listener "http HTTP 80" (ohne hostname). Kein HTTPS-Listener.

# Flux-Kustomizations (Namen, Pfade, SOPS, Abhängigkeiten)
kubectl get kustomizations -n flux-system \
  -o custom-columns=NAME:.metadata.name,PATH:.spec.path,SOPS:.spec.decryption.provider,DEPENDS:.spec.dependsOn[*].name
# Erwartung u. a.: infrastructure-networking (./infrastructure/controllers/networking, sops),
#                  infrastructure-cert-manager (./infrastructure/controllers/cert-manager),
#                  keine Kustomization liest ./infrastructure/controllers/networking/certificates

# cert-manager: Namespace, CRDs, vorhandene Issuer
kubectl get deploy -A -l app.kubernetes.io/name=cert-manager -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name
kubectl get crd clusterissuers.cert-manager.io certificates.cert-manager.io
kubectl get clusterissuer,issuer -A 2>/dev/null
# Erwartung: Namespace cert-manager; CRDs vorhanden; kein ACME-Issuer
#            (vorhandene Issuer gehören zum Barman-Plugin — nicht anfassen)

# Tunnel: Catch-all zeigt auf den HTTP-Listener
grep -A2 'ingress:' infrastructure/controllers/networking/cloudflared/configmap.yaml
# Erwartung: service: http://cilium-gateway-pantheon-gateway.default.svc.cluster.local:80

# SOPS-Regel
cat .sops.yaml
# Erwartung: path_regex .*\.ya?ml$, encrypted_regex ^(data|stringData)$ -> jede Secret-Datei wird verschlüsselt

# Mail: DNS für noreply@rm-it.org unverändert seit AFFiNE Teil G?
R=@1.1.1.1
dig +short MX rm-it.org $R
dig +short TXT rm-it.org $R | grep -i 'v=spf1'
dig +short TXT _dmarc.rm-it.org $R
dig +short TXT s1-ionos._domainkey.rm-it.org $R | head -c 40; echo
# Erwartung: 10 mx00.ionos.de. / 10 mx01.ionos.de.; genau ein SPF mit include:_spf-eu.ionos.com;
#            v=DMARC1; p=none; DKIM-Schlüssel nicht leer
grep -n 'MAILER_HOST\|MAILER_PORT\|MAILER_USER' -A1 apps/pantheon/affine/deployment.yaml
# Erwartung: smtp.ionos.de / "587" / noreply@rm-it.org (Referenz für Block C und D)

# StorageClass: Erweiterung möglich?
kubectl get storageclass qnap-iscsi -o jsonpath='{.allowVolumeExpansion}{"\n"}'

# Kapazität der Worker
kubectl top nodes
kubectl describe nodes | grep -A6 "Allocated resources" | grep -E "cpu|memory"

# HTTPRoute-Timeouts von der installierten CRD unterstützt?
kubectl explain httproute.spec.rules.timeouts.request >/dev/null && echo TIMEOUTS_OK
```

## 0.3 — Versionen ermitteln (konkrete Tags, nie wandernde)

```bash
# OpenCloud: höchste 7.2.x der Production-Linie (Release-Notes 7.2.3: 06.08.2026)
git ls-remote --tags --refs https://github.com/opencloud-eu/opencloud 'v7.2.*' \
  | awk -F/ '{print $3}' | sort -V | tail -3
# Gegenprobe: Existiert der Tag im Production-Image (nicht opencloud-rolling)?
V=7.2.3   # auf die höchste Zahl oben setzen, ohne "v"
TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:opencloudeu/opencloud:pull" | jq -r .token)
curl -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.oci.image.index.v1+json" \
  "https://registry-1.docker.io/v2/opencloudeu/opencloud/manifests/$V"
# Erwartung: 200

# rclone: neuestes Release; zum Vergleich der Tag, den Paperless bereits nutzt
git ls-remote --tags --refs https://github.com/rclone/rclone 'v1.*' | awk -F/ '{print $3}' | sort -V | tail -1
grep -rn 'image: .*rclone' apps/pantheon/paperless/ | head -3
```

Keycloak-, Collabora-, Tika- und LDAP-Tags kommen aus 0.4 (Upstream-Stand), jeweils auf den neuesten **Patch derselben Linie** gehoben, wenn verfügbar. Für rclone den Tag nehmen, den Paperless nutzt, sofern er nicht älter als eine Minor-Version ist — dann hebt Renovate beide gemeinsam.

> **⚠️ Stolperstein 16 — `opencloud-rolling` ist nicht die Production-Linie.** Rolling-Releases sind die schnelle Linie mit Features vor der Stabilisierung. Für eine Dateiablage nur `opencloudeu/opencloud:<X.Y.Z>`.

> **Nachtrag 18.11.2026 — Production-Linie gewechselt.** Seit 17.11.2026 ist **9.1.1** die stable/Production-Linie (`opencloudeu/opencloud:9.1.1`); der Update-Kanal (`https://update.opencloud.eu/server.json`, `channels.stable`) markiert 7.2.0–7.2.5 als kritisch. Pantheon läuft seit Block D auf 9.1.1. Die Release-Notes von 9.1.1 kündigen an: **Production-Releases ab April 2027 nur noch mit Abonnement**, Rolling bleibt frei — Entscheidung unter „Bewusst zurückgestellt", Punkt 0. Prüfung vor jeder Linienwahl: `curl -s https://update.opencloud.eu/server.json | jq .channels.stable`.

## 0.4 — Upstream-Compose auslesen

```bash
TMP=$(mktemp -d) && git clone --depth 1 https://github.com/opencloud-eu/opencloud-compose "$TMP/oc"
git -C "$TMP/oc" rev-parse HEAD                     # Commit festhalten
ls "$TMP/oc" "$TMP/oc/idm" "$TMP/oc/config" "$TMP/oc/config/keycloak" "$TMP/oc/config/ldap" "$TMP/oc/config/opencloud"
```

Claude Code liest und notiert in `UPSTREAM.md`:

| # | Was | Quelle | Wofür |
|---|---|---|---|
| a | `image:` von Keycloak, OpenLDAP, Collabora, Tika | `idm/ldap-keycloak.yml`, `weboffice/collabora.yml`, `search/tika.yml` | `__KEYCLOAK_TAG__`, `__COLLABORA_TAG__`, `__TIKA_TAG__`, LDAP-Manifest |
| b | Komplette `environment`-Listen von `opencloud` und `collaboration` in diesen Dateien plus `docker-compose.yml`, `external-proxy/opencloud.yml`; **wie der Notifications-Dienst zusätzlich gestartet wird** (`START_ADDITIONAL_SERVICES` in `.env` → welche Variable im Container, vermutlich `OC_ADD_RUN_SERVICES`) und welche `SMTP_*`-Variablen auf `NOTIFICATIONS_SMTP_*` abgebildet werden | dto., `.env.example` | Abgleich gegen D.4 (Abweichungen begründen), `__ADD_SERVICES_VAR__` |
| c | `entrypoint`/`command` der OpenCloud-Container | `docker-compose.yml` | D.4 (`command`), Init-Logik |
| d | Realm-Datei: Name, Clients (`web`, `OpenCloudDesktop`, `OpenCloudIOS`, `OpenCloudAndroid`) mit Redirect-URIs, Realm-Rollen (`opencloudAdmin`, `opencloudSpaceAdmin`, `opencloudUser`, `opencloudGuest`), Default-Rolle, Mapper für `roles` und `uuid`, LDAP-Federation (`connectionUrl`, `bindDn`, **`editMode`**), enthaltene `users`, vorhandener `smtpServer`-Block, Platzhalter-Mechanismus für Domain/Passwort | `config/keycloak/*.json`, ggf. Entrypoint-Skript | C.3 |
| e | LDAP: Base-DN, Admin-DN, Port, Env-Variablen des Images, Seed-LDIFs und Schema, **welche Einträge Demo-Konten sind** | `idm/ldap-keycloak.yml`, `config/ldap/**` | C.3, Stolperstein 1 |
| f | `config/opencloud/*` (CSP, Proxy, Apps, Passwortliste) und wo sie gemountet werden | `docker-compose.yml` | D.3 |
| g | `cap_add`, `user`, Ports von Collabora; ob `home_mode` gesetzt ist | `weboffice/collabora.yml` | D.5 |

**Init-Flags prüfen** (Wegwerf-Pod, keine Secrets):

```bash
kubectl run oc-init-help --rm -i --quiet --restart=Never -n default \
  --image=docker.io/opencloudeu/opencloud:${V} -- init --help
# Notieren: Flags für "insecure" und Admin-Passwort, ob init ohne TTY interaktiv fragt.
# Daraus __INIT_FLAGS__ ableiten: nicht-interaktiv, Zertifikatsprüfung AN (gültige Zertifikate),
# bei Pflicht-Admin-Passwort einen Zufallswert (idm läuft mit Keycloak nicht, der Wert bleibt ungenutzt).
```

> Falls das Image einen anderen Entrypoint als `opencloud` hat, `--command -- opencloud init --help` verwenden und `command:` in D.4 entsprechend setzen.

## 0.5 — Abgeleitete Werte

| Platzhalter | Regel |
|---|---|
| `__DATA_SIZE__` | `DROPBOX_GB / 1024 × 1,5`, aufgerundet auf volle `Ti`, mindestens `1Ti` (bei 1,5–3 TB also `3Ti`–`5Ti`) |
| `__KEYCLOAK_TAG__`, `__COLLABORA_TAG__`, `__TIKA_TAG__`, `__RCLONE_TAG__` | aus 0.3/0.4 |
| `__INIT_FLAGS__` | aus 0.4 |
| `__ADD_SERVICES_VAR__` | aus 0.4 b (Variable, mit der der Container zusätzliche Dienste startet) |
| `__ACME_EMAIL__` | aus 0.0 |
| OpenCloud-Tag | `7.2.3` im Rezept überall durch die höchste 7.2.x ersetzen |

Feste Werte aus dem Repo (keine Platzhalter mehr): cert-manager-Namespace `cert-manager`, HTTP-Listener `http`, Gateway-Manifest `infrastructure/controllers/networking/pantheon-gateway.yaml`, Flux `infrastructure-networking` und `infrastructure-cert-manager`. Weicht 0.2 davon ab → STOPP.

**Laufzeiten hochrechnen** (für den Abschlussbericht): Vollkopie ≈ `DROPBOX_GB × 8000 / DOWN_MBIT / 3600 × 1,3` Stunden; Off-site-Erstlauf ≈ `DROPBOX_GB × 8000 / UP_MBIT / 3600 × 1,3` Stunden (GB → Mbit: × 8000) (Faktor 1,3 für Protokoll-Overhead und Drosselung). Tagsüber bremst `--bwlimit` den Off-site-Lauf zusätzlich (Block H).

**STOPP-Bedingungen Teil 0:**

| Befund | Warum STOPP |
|---|---|
| Gateway hat bereits einen HTTPS-Listener oder der Listener heißt nicht `http` | Block B müsste angepasst werden — Rico entscheidet |
| Eine Flux-Kustomization liest `networking/certificates` bereits mit | Doppelte Verwaltung in Block B |
| `QNAP_FREE_TB` < `__DATA_SIZE__` × 1,2 (Snapshot-Reserve) | Daten-PVC und Snapshots würden den Pool füllen — *eingetreten 16.11.2026 (2,5 < 3,6), Lösung: 0.6* |
| Mail-DNS weicht von AFFiNE Teil G ab (MX, SPF, DKIM) | Keycloak/OpenCloud-Mails würden abgewiesen — erst klären |
| OpenLDAP-Image aus Upstream stammt von `bitnami`/`bitnamilegacy` ohne laufende Updates | widerspricht Renovate-Strategie (Stolperstein 6) — Rico entscheidet über die Alternative — *eingetreten 16.11.2026, Lösung: Architekturentscheidung 3 (1.2)* |
| Realm `editMode` ist nicht `WRITABLE` | Konten ließen sich nicht in Keycloak anlegen — C.5 müsste auf LDAP-Anlage umgestellt werden |
| Freie Worker-Kapazität < 5 GiB RAM Requests | OpenCloud + Keycloak + Collabora + Tika passen nicht |
| `TIMEOUTS_OK` fehlt | Route-Timeouts in D.6 nicht möglich — Rico entscheidet |
| `DROPBOX_APPS` nennt Apps, die Dropbox als Sync-Ziel nutzen | kein STOPP — in `UPSTREAM.md` unter „Abhängigkeiten der Kündigung" aufnehmen; Block J prüft sie |

**Commit Teil 0** (zwei Commits: Rezept + Steuerung, dann Ergebnisse):

```bash
git add docs/rezepte/rezept-opencloud-pantheon.md CLAUDE.md
git commit -m "docs(opencloud): add recipe 1.1 and switch current project to opencloud"
git add apps/pantheon/opencloud/UPSTREAM.md docs/rezepte/rezept-opencloud-pantheon.md
git commit -m "docs(opencloud): record upstream baseline, versions and cluster facts"
git show --stat HEAD~1 HEAD            # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
```

### Ergebnisprotokoll Teil 0

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Gateway-IP / Listener | `192.168.178.224`, nur `http` | `192.168.178.224`, nur `http HTTP 80` ohne hostname ✅ |
| cert-manager-Namespace | `cert-manager` | `cert-manager`; CRDs da; nur `cnpg-system/selfsigned-issuer`, kein ACME-Issuer; `networking/kustomization.yaml` listet `certificates` nicht ✅ |
| Mail-DNS | wie AFFiNE G.2 | MX `mx00`/`mx01.ionos.de`, ein SPF `include:_spf-eu.ionos.com ~all`, DMARC `p=none`, DKIM `s1-ionos` → CNAME `s1.dkim.ionos.com`, Schlüssel vorhanden; AFFiNE `smtp.ionos.de`/`587`/`noreply@rm-it.org` ✅ |
| Upstream-Commit `opencloud-compose` | SHA | `d4695d235639f7b14b63efef12d67cfbaab557a6` (13.11.2026) |
| OpenCloud-Tag | höchste 7.2.x | `7.2.5` (Manifest 200; 8.x/9.x nur `opencloud-rolling`) |
| Keycloak / Collabora / Tika / OpenLDAP / rclone | konkrete Tags | `26.8.2` / `26.04.6.1.1` / `4.2.0` / ⛔ `bitnamilegacy/openldap:2.6` (STOPP → entfällt, Architekturentscheidung 3) / `1.76.0` |
| `__ADD_SERVICES_VAR__` | Variablenname | `OC_ADD_RUN_SERVICES`; `__INIT_FLAGS__` = `--insecure false` |
| Realm `editMode` / Default-Rolle | `WRITABLE` / `opencloudGuest` | `WRITABLE` / `default-roles-opencloud` ⊃ `opencloudGuest` ✅ |
| Demo-Konten im LDAP-Seed | Liste | `uid=admin` (fester Hash, Standard-Seed!), `alan`, `lynn`, `mary`, `margaret`, `dennis`; 9 Demo-Gruppen; Realm-Demo-Gruppen (u. a. `unix-lovers`→`opencloudAdmin`) |
| `__DATA_SIZE__` | aus `DROPBOX_GB` | 1690 GB → `3Ti`; ⛔ QNAP frei 2,5 TB < 3,6 (STOPP → Freiräumen in 0.6) |
| `allowVolumeExpansion` | `true`/`false` | `true`; Worker ~41 GiB RAM-Requests frei; `TIMEOUTS_OK` ✅ |
| Hochrechnung Kopie / Off-site-Erstlauf | Stunden | ≈ 20 h / ≈ 122 h (≈ 5 Tage), bei 250/40 Mbit/s |
| Abhängigkeiten der Kündigung (`DROPBOX_APPS`) | Liste | SafeInCloud (Passwort-Datenbank), Obsidian (Vault) — Obsidian am 17.12.2026 als nicht betroffen bestätigt: aktive Vaults liegen in iCloud, in Dropbox lag nur ein archivierter Vault |
| Entscheidungen Rico (16.11.2026) | — | Identität: Autoprovisioning ins eingebaute `idm`; WOPI über `cloud.rm-it.org/wopi`, kein `wopi.rm-it.org`; Speicher freiräumen (0.6) |

## 0.6 — Speicher im QNAP-Pool freiräumen *(Rico, ~1 h aktiv, spätestens vor Block F)*

**Warum:** Teil 0 hat einen STOPP ergeben: frei sind 2,5 TB, nötig sind `3Ti` × 1,2 ≈ 3,6 TB (Daten-PVC plus Snapshot-Reserve). Die Trident-LUNs sind *Thin* — das PVC belegt nur, was geschrieben wird. Die Reserve muss aber da sein, bevor Block F 1,7 TB kopiert. Blöcke A–E dürfen parallel laufen; **Block F startet erst, wenn das Ergebnisprotokoll 0.6 ≥ 3,6 TB zeigt.**

**Ausgangslage** (QNAP → Speicher & Snapshots → Übersicht, 16.11.2026):

| Volume | Typ | Belegt / Größe | Maßnahme | Gewinn |
|---|---|---|---|---|
| Transfer | Thin | 186 GB / 341 GB | löschen | ≈ 0,19 TB |
| Abyss Of Hel | Thick | 0,86 GB / 1014 GB | auf 100 GB verkleinern | ≈ 0,9 TB |
| TimeMachine | Thick | 0,94 TB / 2,42 TB | auf 1,5 TB verkleinern (1,5 × 1 TB MacBook) | ≈ 0,9 TB |
| UrdaSot | Thick | 56 GB / 1014 GB | verschlüsselt auf die Storage Box archivieren, dann löschen | ≈ 1,0 TB |
| PrivateCloud | Thin | 1,34 TB / 2,93 TB | **bleibt** bis Block J (HBS-3-Spiegel der Dropbox) | später ≈ 1,34 TB |

Erwartet frei danach: **≈ 5,5 TB** — *korrigiert ≈ 5,3 TB: Transfer lag in einem eigenen SSD-Pool und gibt in Pool 1 nichts frei (17.11.2026).* PrivateCloud kann als Thin-Volume bis zur Dropbox-Quote (2000 GB) noch ≈ 0,5 TB wachsen — auch dann bleibt genug.

> PrivateCloud (1,34 TB) ist kleiner als der Dropbox-Bestand (1690 GB) — der HBS-3-Spiegel ist vermutlich unvollständig und **kein** Ersatz für die Migration über die Dropbox-API (Block F) oder deren Hash-Prüfung (Block G).

> **⏸ [Rico] — Reihenfolge einhalten; alles in der QNAP-Oberfläche bzw. im Browser**
>
> **1. Transfer prüfen und löschen**
> 1. File Station → Freigabeordner von *Transfer* öffnen: Liegt dort etwas, das in die Migration oder ins Archiv gehört? Falls ja, vorher nach *Wolfstavar* verschieben.
> 2. Speicher & Snapshots → Speicher → Speicher/Snapshots → *Transfer* markieren → **Verwalten → Entfernen** → Volume löschen bestätigen.
>
> **2. Abyss Of Hel auf 100 GB verkleinern**
> 1. *Abyss Of Hel* markieren → **Verwalten → Größe ändern** (je nach QTS-Version unter *Aktionen*) → neue Größe **100 GB** → Übernehmen.
> 2. Lässt QNAP das Verkleinern nicht zu (Option fehlt oder Hinweis auf Snapshots): **nichts löschen**, Meldung an Claude Code notieren.
>
> **3. TimeMachine auf 1,5 TB verkleinern**
> 1. Mac: *Systemeinstellungen → Allgemein → Time Machine → Optionen → Backup-Häufigkeit: Manuell* (keine Sicherung während der Größenänderung).
> 2. QNAP: *TimeMachine* markieren → **Verwalten → Größe ändern** → **1,5 TB** → Übernehmen; warten, bis der Status wieder *Bereit* ist.
> 3. Mac: Backup-Häufigkeit zurück auf *Automatisch stündlich*, dann **Backup jetzt erstellen** — muss ohne Fehler durchlaufen.
> 4. Bietet QNAP das Verkleinern nicht an: **nicht** das Volume löschen. Meldung an Claude Code notieren; Ausweg wäre ein neues Thin-Volume mit 1,5 TB und eine frische Time-Machine-Sicherung (Versionsverlauf geht verloren) — das entscheidet Rico gesondert.
>
> **4. UrdaSot verschlüsselt archivieren, prüfen, dann löschen** *(seit 1.2: rclone crypt vom Mac statt HBS 3 — HBS-3-WebDAV verbindet nicht mit Hetzner, obwohl `curl` PROPFIND `207` liefert)*
> 1. **Hetzner-Konsole → Storage Box `u620152` → Sub-Accounts → Sub-Account erstellen:** Basisverzeichnis `urdasot-archiv`, **WebDAV-Support an**, externe Erreichbarkeit an, Kommentar „UrdaSot-Archiv". Passwort im Passwortmanager ablegen als **„Hetzner Storage Box – Sub-Account urdasot-archiv"**. Paperless hat `u620152-sub1`, dieser wurde **`u620152-sub2`** — Block H nutzt deshalb `u620152-sub3`. Zielordner `urdasot` im Sub-Account anlegen.
> 2. **Mac:** `brew install rclone`, Freigabe *Urda Sot* im Finder verbinden (`/Volumes/Urda Sot`). Remotes in **einem eigenen Terminal** anlegen (Passwort und Salt mit `openssl rand -base64 32` erzeugen, das Sub-Account-Passwort per `read -s` einlesen, beide Werte nach der Ausgabe im Passwortmanager ablegen als **„rclone crypt UrdaSot-Archiv – Passwort"** und **„… – Salt"** — ohne beide ist das Archiv wertlos, auch für Hetzner):
>    ```bash
>    rclone config create urdasot-webdav webdav url=https://u620152-sub2.your-storagebox.de/urdasot \
>      vendor=other user=u620152-sub2 pass="$DAV_PW" --obscure > /dev/null
>    rclone config create urdasot-archiv crypt remote=urdasot-webdav: \
>      password="$CRYPT_PW" password2="$CRYPT_SALT" --obscure > /dev/null
>    ```
> 3. **Kopieren** (neues Terminal, Netzteil dran, Deckel offen; `caffeinate -s` wirkt nur am Netzteil, Zuklappen schläft trotzdem). `ls -d` bricht ab, wenn die Freigabe nicht verbunden ist; der Lauf ist wiederaufsetzbar:
>    ```bash
>    ls -d "/Volumes/Urda Sot" && caffeinate -ims rclone copy "/Volumes/Urda Sot" "urdasot-archiv:Urda Sot" \
>      --exclude ".DS_Store" \
>      --transfers 2 --checkers 4 --bwlimit 3.5M \
>      --retries 5 --low-level-retries 20 \
>      --log-file "$HOME/urdasot-archiv-kopie.log" --log-level INFO -P
>    ```
>    Bis `Errors: 0` wiederholen. Dateien mit Namen über ≈ 143 Zeichen scheitern dauerhaft mit `403` (Stolperstein 35): einzeln mit gekürztem Namen per `rclone copyto` hochladen, daneben eine Textdatei `…_ORIGINALNAME.txt` mit dem Originalnamen.
> 4. **Inhalt prüfen** — lädt alles zurück und vergleicht Byte für Byte (Dauer ≈ Upload):
>    ```bash
>    ls -d "/Volumes/Urda Sot" && caffeinate -ims rclone check "/Volumes/Urda Sot" "urdasot-archiv:Urda Sot" \
>      --download --one-way --exclude ".DS_Store" --checkers 4 \
>      --combined "$HOME/urdasot-archiv-check.txt" \
>      --log-file "$HOME/urdasot-archiv-check.log" --log-level INFO -P
>    ```
>    Jede Zeile mit `*` in `urdasot-archiv-check.txt` einzeln nachprüfen (`md5 -q` an der Quelle zweimal, `rclone md5sum --download` am Archiv); falsche Archivkopien mit `rclone copyto --ignore-times` neu hochladen und erneut hashen (Stolperstein 36). Zusätzlich Dateianzahl beider Seiten mit `rclone lsf -R --files-only … | wc -l` vergleichen.
> 5. Erst wenn alle Dateien belegt sind: Freigabe am Mac auswerfen, dann *UrdaSot* markieren → **Verwalten → Entfernen**. Die 5 Snapshots des Volumes verschwinden dabei mit.
> 6. Remotes vom Mac entfernen (`rclone config delete urdasot-archiv`, `rclone config delete urdasot-webdav`) — **erst nachdem** Passwort und Salt nachweislich im Passwortmanager stehen.
>
> **Hinweis zur Langlebigkeit:** Das Archiv ist ein gewöhnliches rclone-crypt-Archiv. Wiederherstellen von jedem Rechner mit rclone: beide Remotes wie in Schritt 2 mit denselben drei Geheimnissen anlegen, dann `rclone copy "urdasot-archiv:Urda Sot" ZIEL`.
>
> **⚠️ Stolperstein 35 — rclone crypt und lange Dateinamen.** Der verschlüsselte Name ist länger als der Klartext; ab ≈ 143 Zeichen überschreitet er die 255 Byte, die WebDAV bei Hetzner zulässt → dauerhaft `403 Forbidden`. Abhilfe einzeln wie in Schritt 3; für Block H (Backup von OpenCloud) gilt dieselbe Grenze — gelöst mit base64 und gekürzten Namen (Stolperstein 41; base32768 hilft bei einer Grenze in Byte nicht).
>
> **⚠️ Stolperstein 36 — stille Lesefehler über SMB im WLAN.** Beim Upload kam eine Datei (gleiche Größe) mit falschem Inhalt an, bei der Prüfung lieferte eine andere einmal falsche Daten. rclone crypt sichert jeden Block mit Poly1305 — ein Fehler auf der Storage Box wäre beim Entschlüsseln aufgefallen, die Daten waren also schon beim Lesen falsch. Darum vor jedem Löschen der Quelle `rclone check --download`, nie nur Größe/Anzahl.
>
> **5. Ergebnis ablesen:** Speicher & Snapshots → Übersicht → Speicherpool 1 → **Freier Speicher**.
>
> **Fortsetzungssatz an Claude Code:** „Speicher freigeräumt, frei: … TB" (Zahl eintragen) — oder die Meldung aus Schritt 2, 3 oder 4.

Claude Code trägt die Werte ins Ergebnisprotokoll 0.6 ein, setzt im Blockplan „0.6 offen" auf ✅ mit Datum und committet (`docs(opencloud): record storage cleanup on qnap`). Bei < 3,6 TB: STOPP, Rico entscheidet (z. B. `__DATA_SIZE__ = 2Ti` mit späterer Erweiterung, `allowVolumeExpansion: true`).

### Ergebnisprotokoll 0.6

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Transfer gelöscht | ja | ✅ 17.11.2026 — lag in einem eigenen SSD-Pool, kein Gewinn für Pool 1 |
| Abyss Of Hel | 100 GB | ✅ 100 GB, Pool 1 danach 3,4 TB frei |
| TimeMachine | 1,5 TB, Time-Machine-Sicherung danach ok | ✅ 1,5 TB, Pool 1 danach 4,4 TB frei; Sicherung: ✅ **Nachtrag 20.11.2026** — altes Abbild nicht reparierbar (`fsck` Status 8), gelöscht; neues Abbild (Ziel per `tmutil setdestination`, weil QTS kein `_adisk._tcp` anbietet), Erstsicherung 696 GB über 5 GHz abgeschlossen 20.11.2026 07:02, Stichprobe gleich |
| UrdaSot-Archiv auf der Storage Box | Sub-Account `u620152-sub2`, Auftrag abgeschlossen | ✅ `u620152-sub2`, rclone crypt vom Mac, fünf Läufe 17.–18.11.2026, letzter Lauf 32,1 GiB in 3 h 48 min, `Errors` 0; 6984 Dateien / 55,58 GiB |
| Wiederherstellungsprobe UrdaSot | Dateien öffnen sich | ✅ `rclone check --download` 18./19.11.2026 (4 h 9 min): 6981 gleich, 2 abweichend → `Cyptopteres am Bach.mp4` Archiv korrekt (Lesefehler bei der Prüfung), `…20211228 - Drum.wav` Archiv falsch → neu hochgeladen, MD5 gleich; Datei mit 189-Zeichen-Namen gekürzt + `…_ORIGINALNAME.txt`, MD5 gleich |
| UrdaSot gelöscht | ja | ✅ 19.11.2026; rclone-Remotes vom Mac entfernt, Zugangsdaten im Passwortmanager (Rico) |
| Freier Speicher nach 0.6 | ≥ 3,6 TB (erwartet ≈ 5,5 TB, korrigiert ≈ 5,3 TB) | ✅ **5,3 TB** — Eingang Block F erfüllt |

---

# Block A — Secrets *(Rico, ~15 Min)*

> **⏸ Dieser ganze Block ist Ricos Teil.** Claude Code führt ihn **nicht** aus. Er erzeugt alle Grund-Secrets in einem Durchgang und verschlüsselt sie, bevor etwas davon in einer Claude-Sitzung sichtbar wird.

## A.1 — Cloudflare-API-Token anlegen *(Weboberfläche)*

**Cloudflare Dashboard → My Profile → API Tokens → Create Token → Custom token:**
- Permissions: **Zone → DNS → Edit** und **Zone → Zone → Read**
- Zone Resources: **Include → Specific zone → `rm-it.org`**
- Token kopieren (wird nur einmal angezeigt).

> Der Token darf nur DNS der einen Zone ändern — cert-manager legt damit kurzlebige `_acme-challenge`-TXT-Einträge an.

## A.2 — Secrets erzeugen und verschlüsseln *(eigenes Terminal, vier Schritte)*

Muster wie AFFiNE G.4: `umask 077`, `kubectl create secret … --dry-run=client` maskiert Sonderzeichen (wichtig für das IONOS-Passwort) und spricht nicht mit dem Cluster. Bricht `sops` ab, wird die Klartextdatei gelöscht. **Eingaben stehen in eigenen Schritten** — nie zusammen mit anderen Zeilen einfügen. Ein **neues Terminal-Fenster** nur für diesen Abschnitt öffnen (⌘N).

**Schritt 1 — vorbereiten** *(ohne Eingabe, im Ganzen einfügen)*:

```bash
cd ~/k8s-cluster && umask 077 && mkdir -p apps/pantheon/opencloud infrastructure/controllers/networking/certificates && for f in infrastructure/controllers/databases/pantheon-pg/keycloak-db-role-secret.yaml apps/pantheon/opencloud/opencloud-secret.yaml apps/pantheon/opencloud/opencloud-smtp-secret.yaml infrastructure/controllers/networking/certificates/cloudflare-api-token-secret.yaml; do test -e "$f" && echo "ABBRUCH: $f existiert schon"; done; echo VORBEREITET
# Erwartung: nur VORBEREITET
```

**Schritt 2 — Cloudflare-Token** *(einzeln einfügen, dann Token einfügen + Enter)*:

```bash
printf 'Cloudflare-API-Token (cert-manager, DNS-01 rm-it.org): '; read -rs CF_TOKEN; echo; echo "Länge: ${#CF_TOKEN}"
```

**Schritt 3 — Postfachpasswort** *(einzeln einfügen, dann Passwort einfügen + Enter)*:

```bash
printf 'Postfachpasswort noreply@rm-it.org (IONOS, wie affine-smtp): '; read -rs SMTP_PW; echo; echo "Länge: ${#SMTP_PW}"
```

**Schritt 4 — erzeugen und verschlüsseln** *(ohne Eingabe, im Ganzen einfügen; Subshell übernimmt beide Variablen)*:

```bash
(
cd ~/k8s-cluster || exit 1
D=infrastructure/controllers/databases/pantheon-pg
O=apps/pantheon/opencloud
C=infrastructure/controllers/networking/certificates
test -n "$CF_TOKEN" && test -n "$SMTP_PW" || { echo "ABBRUCH: Token oder Postfachpasswort leer"; exit 1; }
KC_DBPW=$(openssl rand -hex 24)
KC_ADMINPW=$(openssl rand -hex 16)

kubectl create secret generic keycloak-db-role -n databases --type=kubernetes.io/basic-auth \
  --from-literal=username=keycloak --from-literal=password="$KC_DBPW" \
  --dry-run=client -o yaml > "$D/keycloak-db-role-secret.yaml"
kubectl create secret generic opencloud-secret -n opencloud \
  --from-literal=keycloak-db-password="$KC_DBPW" \
  --from-literal=keycloak-admin-password="$KC_ADMINPW" \
  --dry-run=client -o yaml > "$O/opencloud-secret.yaml"
kubectl create secret generic opencloud-smtp -n opencloud \
  --from-literal=smtp-password="$SMTP_PW" \
  --dry-run=client -o yaml > "$O/opencloud-smtp-secret.yaml"
kubectl create secret generic cloudflare-api-token -n cert-manager \
  --from-literal=api-token="$CF_TOKEN" \
  --dry-run=client -o yaml > "$C/cloudflare-api-token-secret.yaml"

for f in "$D/keycloak-db-role-secret.yaml" "$O/opencloud-secret.yaml" \
         "$O/opencloud-smtp-secret.yaml" "$C/cloudflare-api-token-secret.yaml"; do
  sops --encrypt --in-place "$f" || { rm -f "$f"; echo "ABBRUCH: sops bei $f, Datei entfernt"; }
done

echo
echo "Keycloak-Bootstrap-Admin (Realm master, temporär) – Benutzer: kcadmin  Passwort: $KC_ADMINPW"
echo
grep -c 'ENC\[' "$D/keycloak-db-role-secret.yaml" "$O/opencloud-secret.yaml" \
  "$O/opencloud-smtp-secret.yaml" "$C/cloudflare-api-token-secret.yaml"
)
# Erwartung: je Datei eine Zahl >= 2
```

Passwort im Passwortmanager ablegen als **„Keycloak-Bootstrap-Admin kcadmin (Realm master, temporär)"** (gebraucht in C.5, danach nur noch für einen Neuaufbau). Dann **einzeln** `unset CF_TOKEN SMTP_PW; clear; exit` und das Fenster schließen.

> **⚠️ Stolperstein 20 — `.sops.yaml` verschlüsselt nur `data`/`stringData`.** `kubectl create … -o yaml` schreibt die Werte unter `data` (Base64) — die Regel greift. Ein `grep -c 'ENC\['` von `0` heißt: Datei ist Klartext — nicht committen.

> Das Keycloak-DB-Passwort wird zweimal gebraucht (Rolle in `databases`, App in `opencloud`). Aus derselben Variable im selben Block erzeugt, können die beiden Stellen nicht auseinanderlaufen (AFFiNE A.1). Das IONOS-Passwort ist dasselbe wie in `affine-smtp` (Stolperstein 24).

**Fortsetzungssatz an Claude Code:** „Secrets für OpenCloud liegen bereit, starte Block B."

---

# Block B — HTTPS am Gateway, LAN-Direktweg *(Claude Code, ohne HALT)*

**Ziel:** Wildcard-Zertifikat `*.rm-it.org` und ein HTTPS-Listener am `pantheon-gateway`. Danach sind alle `*.rm-it.org`-Routen im LAN per HTTPS erreichbar, sobald ein Hostname auf `192.168.178.224` auflöst.

## B.1 — Eingangsprüfung

```bash
grep -c 'ENC\[' infrastructure/controllers/networking/certificates/cloudflare-api-token-secret.yaml
grep -E '^\s+api-token:' infrastructure/controllers/networking/certificates/cloudflare-api-token-secret.yaml
# Erwartung: Zahl >= 2; Wertzeile beginnt mit ENC[
```

## B.2 — Issuer, Zertifikat, Flux-Kustomization

`infrastructure/controllers/networking/certificates/clusterissuer-letsencrypt-dns.yaml`:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-dns
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: __ACME_EMAIL__
    privateKeySecretRef:
      name: letsencrypt-dns-account-key
    solvers:
      - dns01:
          cloudflare:
            apiTokenSecretRef:
              name: cloudflare-api-token
              key: api-token
        selector:
          dnsZones:
            - rm-it.org
```

`infrastructure/controllers/networking/certificates/certificate-wildcard-rm-it-org.yaml`:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: wildcard-rm-it-org
  namespace: default            # Namespace des Gateways — der Listener liest das Secret von hier
spec:
  secretName: wildcard-rm-it-org-tls
  issuerRef:
    kind: ClusterIssuer
    name: letsencrypt-dns
  dnsNames:
    - "*.rm-it.org"
```

`infrastructure/controllers/networking/certificates/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - cloudflare-api-token-secret.yaml
  - clusterissuer-letsencrypt-dns.yaml
  - certificate-wildcard-rm-it-org.yaml
```

`clusters/pantheon/infrastructure-certificates.yaml` — eigener Schalter, nach cert-manager (Operator/CR-Split wie beim Barman-Plugin):

```yaml
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: infrastructure-certificates
  namespace: flux-system
spec:
  interval: 10m
  dependsOn:
    - name: infrastructure-cert-manager
  sourceRef:
    kind: GitRepository
    name: flux-system
  path: ./infrastructure/controllers/networking/certificates
  prune: true
  wait: false
  decryption:
    provider: sops
    secretRef:
      name: sops-age
```

> **Prüfen vor dem Commit:** `infrastructure/controllers/networking/kustomization.yaml` listet ihre Ressourcen explizit (`lb-ip-pool.yaml`, `l2-announcement-policy.yaml`, `pantheon-gateway.yaml`, `cloudflared`) und darf `certificates` **nicht** aufnehmen — sonst würde dasselbe Objekt von zwei Flux-Kustomizations verwaltet.

## B.3 — Committen, Zertifikat abwarten

```bash
kubectl kustomize infrastructure/controllers/networking/certificates/ > /dev/null && echo BUILD_OK
git add infrastructure/controllers/networking/certificates/ clusters/pantheon/infrastructure-certificates.yaml
git commit -m "feat(certs): add letsencrypt dns-01 issuer and wildcard certificate"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux get kustomizations infrastructure-certificates
kubectl wait --for=condition=Ready clusterissuer/letsencrypt-dns --timeout=3m
kubectl wait --for=condition=Ready certificate/wildcard-rm-it-org -n default --timeout=10m
# Erwartung: beide "condition met"
```

> Läuft das Warten ins Zeitlimit: `kubectl describe challenge -A` lesen (lesend erlaubt). Typisch: Token ohne `Zone:Read` oder falsche Zone. Let's Encrypt erlaubt nur wenige fehlgeschlagene Validierungen pro Stunde — nicht wiederholt neu anstoßen, sondern STOPP und berichten.

## B.4 — HTTPS-Listener

In `infrastructure/controllers/networking/pantheon-gateway.yaml` unter `spec.listeners` **nach** dem Listener `http` ergänzen, `http` unverändert lassen:

```yaml
    - name: https
      protocol: HTTPS
      port: 443
      hostname: "*.rm-it.org"
      tls:
        mode: Terminate
        certificateRefs:
          - kind: Secret
            name: wildcard-rm-it-org-tls
      allowedRoutes:
        namespaces:
          from: All
```

```bash
kubectl kustomize infrastructure/controllers/networking/ > /dev/null && echo BUILD_OK
git add infrastructure/controllers/networking/pantheon-gateway.yaml
git commit -m "feat(networking): add https listener for *.rm-it.org to gateway"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-networking
flux get kustomizations infrastructure-networking
# Erwartung: READY True (die Kustomization hat wait: true — ein nicht programmierbarer Listener fiele hier auf)
```

> **⚠️ Stolperstein 23 — Tunnel bleibt auf dem HTTP-Listener.** `cloudflared` liefert per `http://…:80` an den Listener `http`. Das ist gewollt: Routen, die nur am Listener `https` hängen (Keycloak-Administration), sind dadurch von außen unerreichbar. Den Tunnel nicht auf `https://` umstellen, ohne Architekturentscheidung 2, Punkt 3 neu zu bewerten.

## B.5 — Verifizieren

```bash
kubectl get gateway -n default pantheon-gateway \
  -o jsonpath='{range .status.listeners[*]}{.name} {.attachedRoutes} {.conditions[?(@.type=="Programmed")].status}{"\n"}{end}'
# Erwartung: Listener "https" mit Programmed=True; attachedRoutes = Zahl der *.rm-it.org-Routen

# Eine bestehende *.rm-it.org-Route per HTTPS über die LAN-IP ansprechen (DNS-unabhängig):
HOST=$(kubectl get httproute -A -o jsonpath='{range .items[*]}{.spec.hostnames[0]}{"\n"}{end}' | grep 'rm-it.org$' | head -1)
curl -sS -o /dev/null -w "%{http_code}\n" --resolve "$HOST:443:192.168.178.224" "https://$HOST/"
echo | openssl s_client -connect 192.168.178.224:443 -servername "$HOST" 2>/dev/null \
  | openssl x509 -noout -issuer -subject -enddate
# Erwartung: HTTP-Code der App (200/302); issuer Let's Encrypt; subject CN=*.rm-it.org
```

> Bestehende Routen (Homepage, AFFiNE …) hängen jetzt zusätzlich am HTTPS-Listener. Wirksam wird das im LAN erst, wenn AdGuard ihren Namen auf die Gateway-IP umschreibt — für sie ändert sich also nichts, bis Rico das ausdrücklich will.

### Ergebnisprotokoll Block B

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| ClusterIssuer Ready | True | True (condition met) |
| Certificate Ready, Ablaufdatum | True, +90 Tage | True; 16.11.2026 → 14.02.2027, Erneuerung ab 15.01.2027 |
| Listener `https` Programmed | True | True, ResolvedRefs True, attachedRoutes 3 (affine, homepage, paperless); `http` unverändert (4, True) |
| `curl --resolve` auf bestehende Route | 200/302, LE-Zertifikat | `affine.rm-it.org`: 200; issuer Let's Encrypt YR1, CN=*.rm-it.org; HTTP-Listener weiter 200 |

---

# Block C — Identität: Keycloak-Datenbank, Keycloak *(1 HALT)*

## C.1 — Eingangsprüfung

```bash
grep -c 'ENC\[' infrastructure/controllers/databases/pantheon-pg/keycloak-db-role-secret.yaml \
  apps/pantheon/opencloud/opencloud-secret.yaml apps/pantheon/opencloud/opencloud-smtp-secret.yaml
grep -E '^\s+smtp-password:' apps/pantheon/opencloud/opencloud-smtp-secret.yaml | grep -c 'ENC\['
kubectl get certificate -n default wildcard-rm-it-org -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}{"\n"}'
test -f apps/pantheon/opencloud/UPSTREAM.md && echo UPSTREAM_OK
# Erwartung: Zahlen >= 2; 1; True; UPSTREAM_OK
```

## C.2 — Datenbank-Rolle und Datenbank (sofort live, wie AFFiNE A.2)

`infrastructure/controllers/databases/pantheon-pg/keycloak-role.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: DatabaseRole
metadata:
  name: keycloak
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: keycloak
  ensure: present
  login: true
  passwordSecret:
    name: keycloak-db-role
```

`infrastructure/controllers/databases/pantheon-pg/keycloak-database.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: keycloak
  namespace: databases
spec:
  cluster:
    name: pantheon-pg
  name: keycloak
  owner: keycloak
```

In `infrastructure/controllers/databases/pantheon-pg/kustomization.yaml` am Ende anhängen — Secret und Role vor der Database:

```yaml
  - keycloak-db-role-secret.yaml
  - keycloak-role.yaml
  - keycloak-database.yaml
```

```bash
kubectl kustomize infrastructure/controllers/databases/pantheon-pg/ > /dev/null && echo BUILD_OK
D=infrastructure/controllers/databases/pantheon-pg
git add "$D/keycloak-db-role-secret.yaml" "$D/keycloak-role.yaml" "$D/keycloak-database.yaml" "$D/kustomization.yaml"
git commit -m "feat(databases): add keycloak role and database for opencloud"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization infrastructure-databases-cluster
kubectl get database keycloak -n databases -o jsonpath='{.status.applied}{"\n"}'
# Erwartung: true
```

## C.3 — Namespace, Keycloak, Routen

`apps/pantheon/opencloud/namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: opencloud
  labels:
    # Collabora braucht zusätzliche Capabilities (MKNOD o. ä., Teil 0.4 g) -> 'baseline'.
    # Alle übrigen Pods setzen trotzdem restricted-konforme securityContexts.
    pod-security.kubernetes.io/enforce: baseline
    pod-security.kubernetes.io/warn: baseline
```

### C.3.1 — entfällt seit 1.2

Kein OpenLDAP mehr (Architekturentscheidung 3). Die Nummer bleibt, damit Verweise stabil sind.

> **⚠️ Stolperstein 1 — Demo-Konten mit bekannten Passwörtern.** Upstreams Realm-Datei für den Autoprovisioning-Modus enthält sechs Konten (`admin`, `alan`, `dennis`, `lynn`, `margaret`, `mary`) und neun Demo-Gruppen, darunter `unix-lovers` mit der Rolle `opencloudAdmin`. Auf einer öffentlich erreichbaren Instanz sind das offene Türen. C.3.2 leert `users` und `groups` vollständig. OpenCloud selbst legt kein Admin-Konto an (`OC_ADMIN_USER_ID=""` in D.4; Gegenprobe D.9). Liste der entfernten Einträge in `UPSTREAM.md`.

> **⚠️ Stolperstein 6 — Bitnami-Images.** Bitnami hat seinen Katalog 2025 hinter ein Abonnement verschoben; `bitnamilegacy/*` bekommt keine Updates mehr. In 1.1 betraf das OpenLDAP — deshalb seit 1.2 kein LDAP (Architekturentscheidung 3). Taucht ein solches Image später in einer Upstream-Datei auf: nicht übernehmen, STOPP.

### C.3.2 — Realm-Datei (`apps/pantheon/opencloud/keycloak/opencloud-realm.json`)

Aus der Upstream-Realm-Datei **`config/keycloak/opencloud-realm-autoprovisioning.dist.json`**, mit diesen Änderungen (per `jq`, Diff in `UPSTREAM.md`):

1. Alle Upstream-Domains (`cloud.opencloud.test`, `keycloak.opencloud.test`, …) → Pantheon-Hostnamen.
2. `"registrationAllowed": false`, `"bruteForceProtected": true`, `"resetPasswordAllowed": true` (Passwort vergessen per Mail), `"verifyEmail": false`, `"loginWithEmailAllowed": true`, `"actionTokenGeneratedByAdminLifespan": 259200` (Einladungslinks 72 h gültig statt 12 h).
3. `users` **und** `groups` leeren (Stolperstein 1).
4. **Default-Rolle** `default-roles-opencloud` um die Realm-Rolle `opencloudGuest` ergänzen. In der Autoprovisioning-Datei enthält sie keine OpenCloud-Rolle — ein neues Konto hätte sonst keine Rolle. So ist jedes neue Konto zunächst Gast (Stolperstein 2). Keine Klartext-Passwörter in Git; Keycloak ersetzt `${…}` beim Import aus Umgebungsvariablen.
5. **`smtpServer`** setzen (vorhandenen Upstream-Block ersetzen) — Werte wie AFFiNE Teil G:
   ```json
   "smtpServer": {
     "host": "smtp.ionos.de",
     "port": "587",
     "from": "noreply@rm-it.org",
     "fromDisplayName": "Pantheon Cloud",
     "replyTo": "noreply@rm-it.org",
     "envelopeFrom": "noreply@rm-it.org",
     "starttls": "true",
     "ssl": "false",
     "auth": "true",
     "user": "noreply@rm-it.org",
     "password": "${SMTP_PASSWORD}"
   }
   ```
6. `"internationalizationEnabled": true`, `"supportedLocales": ["de", "en"]`, `"defaultLocale": "de"` — Login-Seite und Mails für Bandkollegen auf Deutsch.
7. Clients, Rollen und Mapper sonst unverändert. Keine LDAP-Federation (die Autoprovisioning-Datei enthält keine).
8. **`components["org.keycloak.keys.KeyProvider"]` löschen** — die Upstream-Datei enthält echte Schlüssel (RSA-`privateKey`, HMAC- und AES-`secret`), öffentlich auf GitHub. Ohne den Abschnitt erzeugt Keycloak beim Import eigene (Stolperstein 29).
9. `"loginTheme": ""` — das Upstream-Theme `opencloud` wird nicht eingebunden; Keycloak nutzt seine Standard-Anmeldeseite.

```bash
R=apps/pantheon/opencloud/keycloak/opencloud-realm.json
jq -e '.registrationAllowed == false and .bruteForceProtected == true and .resetPasswordAllowed == true
       and ((.users // []) | length == 0) and ((.groups // []) | length == 0)
       and ((.components["org.keycloak.storage.UserStorageProvider"] // []) | length == 0)
       and ([.roles.realm[] | select(.name == "default-roles-opencloud") | .composites.realm[]] | index("opencloudGuest") != null)
       and .smtpServer.host == "smtp.ionos.de" and .smtpServer.from == "noreply@rm-it.org"
       and .smtpServer.password == "${SMTP_PASSWORD}"' "$R" && echo REALM_OK
grep -c 'opencloud.test' "$R"
grep -cE '"password"\s*:\s*"[^$]' "$R"
jq -c '[(.components["org.keycloak.keys.KeyProvider"] // [] | length),
        ([paths as $p | select(($p[-1]|tostring)|test("^(privateKey|certificate)$"))] | length),
        ([.. | objects | .secret? // empty | select(test("^\\*+$")|not)] | length)]' "$R"
# Erwartung: REALM_OK; 0; 0; [0,0,0]  (kein Passwort im Klartext, nur ${…}-Platzhalter; kein Schlüsselmaterial)
```

> **⚠️ Stolperstein 29 — Schlüssel in der Upstream-Realm-Datei.** `opencloud-realm-autoprovisioning.dist.json` (Upstream `d4695d2`) enthält das Schlüsselmaterial des Exports: RSA-Signaturschlüssel, HMAC- und AES-Secrets. Importiert, signierte Keycloak Tokens mit einem öffentlich bekannten Schlüssel — jeder könnte sich ein Token mit `opencloudAdmin` ausstellen, OpenCloud prüft per Signatur (`jwt`). Deshalb Punkt 8 und die `[0,0,0]`-Prüfung. Gegenprobe nach dem Import: das `x5c`-Zertifikat aus `/realms/openCloud/protocol/openid-connect/certs` ist **nicht** das aus der Upstream-Datei (C.4).

> **⚠️ Stolperstein 30 — Dateiname = Realm-Name.** Keycloak 26.8 bricht `--import-realm` ab, wenn der Dateiname nicht zum Realm passt (`File name / realm name mismatch … should be openCloud-realm.json`), Groß-/Kleinschreibung zählt. Im `configMapGenerator` deshalb `openCloud-realm.json=keycloak/opencloud-realm.json`.

> **⚠️ Stolperstein 3 — Der Realm-Import läuft nur einmal.** `--import-realm` überspringt einen bereits existierenden Realm. Die Datei in Git ist der **Anfangszustand**; spätere Änderungen (Konten, OTP, Rollen, **SMTP**) leben in der Datenbank. Wer den Realm neu importieren will, muss ihn vorher löschen. Ein geändertes IONOS-Passwort trägt Rico deshalb zusätzlich in der Admin-Konsole ein (Stolperstein 24).

### C.3.3 — Keycloak (`apps/pantheon/opencloud/keycloak/keycloak.yaml`)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keycloak
  namespace: opencloud
spec:
  replicas: 1
  selector:
    matchLabels:
      app: keycloak
  template:
    metadata:
      labels:
        app: keycloak
    spec:
      enableServiceLinks: false
      securityContext:
        runAsNonRoot: true
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: keycloak
          # renovate: datasource=docker depName=quay.io/keycloak/keycloak
          image: quay.io/keycloak/keycloak:__KEYCLOAK_TAG__
          imagePullPolicy: IfNotPresent
          args: ["start", "--import-realm"]
          env:
            - name: KC_DB
              value: postgres
            - name: KC_DB_URL
              value: jdbc:postgresql://pantheon-pg-rw.databases.svc.cluster.local:5432/keycloak
            - name: KC_DB_USERNAME
              value: keycloak
            - name: KC_DB_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: opencloud-secret
                  key: keycloak-db-password
            - name: KC_HOSTNAME
              value: https://keycloak.rm-it.org
            - name: KC_HOSTNAME_ADMIN
              value: https://keycloak-admin.rm-it.org
            - name: KC_HTTP_ENABLED
              value: "true"
            - name: KC_PROXY_HEADERS
              value: xforwarded
            - name: KC_HEALTH_ENABLED
              value: "true"
            - name: KC_BOOTSTRAP_ADMIN_USERNAME
              value: kcadmin
            - name: KC_BOOTSTRAP_ADMIN_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: opencloud-secret
                  key: keycloak-admin-password
            - name: SMTP_PASSWORD              # Platzhalter in der Realm-Datei (smtpServer.password)
              valueFrom:
                secretKeyRef:
                  name: opencloud-smtp
                  key: smtp-password
          ports:
            - name: http
              containerPort: 8080
            - name: management
              containerPort: 9000
          startupProbe:
            httpGet:
              path: /health/started
              port: management
            periodSeconds: 10
            failureThreshold: 60
          readinessProbe:
            httpGet:
              path: /health/ready
              port: management
            periodSeconds: 15
          livenessProbe:
            httpGet:
              path: /health/live
              port: management
            periodSeconds: 30
            failureThreshold: 5
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: realm
              mountPath: /opt/keycloak/data/import
              readOnly: true
          resources:
            requests:
              memory: 512Mi
              cpu: 250m
            limits:
              memory: 1536Mi
      volumes:
        - name: realm
          configMap:
            name: keycloak-realm
---
apiVersion: v1
kind: Service
metadata:
  name: keycloak
  namespace: opencloud
spec:
  selector:
    app: keycloak
  ports:
    - name: http
      port: 8080
      targetPort: 8080
```

> **Warum `KC_BOOTSTRAP_ADMIN_*`?** Seit Keycloak 26 ist das der Weg für den ersten Admin; `KEYCLOAK_ADMIN` aus älteren Compose-Dateien ist veraltet. Der Bootstrap-Admin ist ausdrücklich **temporär** — Rico ersetzt ihn in C.5 durch ein dauerhaftes Konto (Stolperstein 17).

### C.3.4 — Routen (`apps/pantheon/opencloud/httproutes.yaml`, erster Teil)

```yaml
# Öffentlich (HTTP- und HTTPS-Listener): nur der OpenCloud-Realm und statische Ressourcen.
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: keycloak
  namespace: opencloud
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
  hostnames:
    - keycloak.rm-it.org
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /realms/openCloud
        - path:
            type: PathPrefix
            value: /resources
      filters:
        - type: RequestHeaderModifier   # Tunnel -> HTTP-Listener: Envoy überschreibt X-Forwarded-Proto mit http
          requestHeaderModifier:        # -> OpenCloud 308-Schleife, Keycloak-Cookies ohne Secure (Stolperstein 5).
            set:                        # Außen erzwingt Cloudflare HTTPS ("Always Use HTTPS"), am HTTPS-Listener ohnehin https.
              - name: X-Forwarded-Proto
                value: https
      backendRefs:
        - name: keycloak
          port: 8080
---
# Administration: NUR am HTTPS-Listener. Der Tunnel liefert an den HTTP-Listener -> von außen nicht erreichbar.
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: keycloak-admin
  namespace: opencloud
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
      sectionName: https
  hostnames:
    - keycloak-admin.rm-it.org
  rules:
    - backendRefs:
        - name: keycloak
          port: 8080
```

Dritte Route — der `master`-Realm auf dem Haupt-Hostnamen, **nur am HTTPS-Listener** (Stolperstein 31):

```yaml
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: keycloak-master-lan
  namespace: opencloud
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
      sectionName: https
  hostnames:
    - keycloak.rm-it.org
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /realms/master
      backendRefs:
        - name: keycloak
          port: 8080
```

> **⚠️ Stolperstein 31 — Admin-Konsole meldet über den Haupt-Hostnamen an.** Mit `KC_HOSTNAME_ADMIN` läuft die Konsole unter `keycloak-admin.rm-it.org`, ihr `authServerUrl` ist aber `KC_HOSTNAME` (`https://keycloak.rm-it.org`). Die Konsole prüft dort `/realms/master/protocol/openid-connect/3p-cookies/…` — ohne die Route oben 404 und die Meldung „Timeout when waiting for 3rd party check iframe message". Die Route hängt nur am Listener `https`: im LAN erreichbar, über den Tunnel (HTTP-Listener) bleibt `/realms/master` 404 (C.4/2).

> **⚠️ Stolperstein 4 — `/realms/` wäre zu breit.** Die Keycloak-Doku empfiehlt `/realms/` öffentlich freizugeben. Darunter liegt aber auch `/realms/master` — der Admin-Realm mit Token-Endpunkt. Hier wird bewusst nur `/realms/openCloud` freigegeben.

### C.3.5 — Kustomization und Flux-Schalter

`apps/pantheon/opencloud/kustomization.yaml` (Stand Block C):

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - namespace.yaml
  - opencloud-secret.yaml
  - opencloud-smtp-secret.yaml
  - keycloak/keycloak.yaml
  - httproutes.yaml
configMapGenerator:
  - name: keycloak-realm
    namespace: opencloud
    files:
      - openCloud-realm.json=keycloak/opencloud-realm.json   # Keycloak 26.8: Dateiname = Realm-Name (Stolperstein 30)
```

`clusters/pantheon/apps-opencloud.yaml` (Vorlage `apps-affine.yaml`):

```yaml
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: apps-opencloud
  namespace: flux-system
spec:
  interval: 10m
  sourceRef:
    kind: GitRepository
    name: flux-system
  path: ./apps/pantheon/opencloud
  prune: true
  wait: false
  decryption:
    provider: sops
    secretRef:
      name: sops-age
```

## C.4 — Ausrollen und prüfen

```bash
kubectl kustomize apps/pantheon/opencloud/ > /dev/null && echo BUILD_OK
grep -rn '__[A-Z_]*__' apps/pantheon/opencloud/ || echo NO_PLACEHOLDERS
O=apps/pantheon/opencloud
git add "$O/kustomization.yaml" "$O/namespace.yaml" "$O/opencloud-secret.yaml" "$O/opencloud-smtp-secret.yaml" \
  "$O/keycloak" "$O/httproutes.yaml" clusters/pantheon/apps-opencloud.yaml
git commit -m "feat(opencloud): add identity layer with keycloak"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
flux get kustomizations apps-opencloud
kubectl rollout status deploy/keycloak -n opencloud --timeout=10m
kubectl logs -n opencloud deploy/keycloak --since=15m | grep -iE 'import|realm|error' | head -20
# Erwartung: Realm "openCloud" importiert; keine Fehlerzeilen zu SMTP
```

**Prüfungen (alle DNS-unabhängig über `--resolve`):**

```bash
GW=192.168.178.224
# 1. Realm erreichbar, Issuer korrekt (HTTPS-Listener)
curl -s --resolve keycloak.rm-it.org:443:$GW \
  https://keycloak.rm-it.org/realms/openCloud/.well-known/openid-configuration | jq -r .issuer
# Erwartung: https://keycloak.rm-it.org/realms/openCloud

# 2. Tunnel-Pfad simulieren (HTTP-Listener): master-Realm und Admin-Host gesperrt
curl -s -o /dev/null -w "%{http_code}\n" -H "Host: keycloak.rm-it.org" http://$GW/realms/master/
curl -s -o /dev/null -w "%{http_code}\n" -H "Host: keycloak-admin.rm-it.org" http://$GW/
# Erwartung: 404 und 404

# 2b. master-Realm im LAN (HTTPS-Listener) erreichbar — für die Admin-Konsole (Stolperstein 31)
curl -s -o /dev/null -w "%{http_code}\n" --resolve keycloak.rm-it.org:443:$GW \
  https://keycloak.rm-it.org/realms/master/protocol/openid-connect/3p-cookies/step1.html
# Erwartung: 200

# 3. Admin-Host über HTTPS (nur LAN)
curl -s -o /dev/null -w "%{http_code}\n" --resolve keycloak-admin.rm-it.org:443:$GW https://keycloak-admin.rm-it.org/admin/
# Erwartung: 200 oder 302

# 4. Keine Konten und Gruppen im importierten Anfangszustand (Demo-Einträge entfernt)
jq -c '[((.users // []) | length), ((.groups // []) | length)]' apps/pantheon/opencloud/keycloak/opencloud-realm.json
# Erwartung: [0,0]

# 5. Eigener Signaturschlüssel, nicht der aus Upstream (Stolperstein 29)
curl -s --resolve keycloak.rm-it.org:443:$GW https://keycloak.rm-it.org/realms/openCloud/protocol/openid-connect/certs \
  | jq -r '.keys[] | select(.use=="sig") | .x5c[0]' | head -c 40; echo
# Erwartung: anders als der Anfang von rsa-generated.certificate in der Upstream-Datei
```

## C.5 — ⏸ HALT: DNS im LAN und Keycloak-Konten *(Rico, ~15 Min)*

> **⏸ HALT [Rico]**
>
> **1. AdGuard Home** (`http://192.168.178.53` → Filter → DNS-Umschreibungen) — je ein Eintrag auf `192.168.178.224`:
> `cloud.rm-it.org`, `keycloak.rm-it.org`, `keycloak-admin.rm-it.org`, `collabora.rm-it.org`
>
> **2. FRITZ!Box** (Heimnetz → Netzwerk → Netzwerkeinstellungen → DNS-Rebind-Schutz): dieselben vier Namen als Ausnahmen eintragen — wie bei den Omni-Hostnamen, jeder Name einzeln.
>
> **3. Keycloak-Administration** — `https://keycloak-admin.rm-it.org/admin/` öffnen, mit `kcadmin` und dem Passwort aus Block A anmelden:
> 1. Realm **master** → Users → **eigenes dauerhaftes Admin-Konto** `rico-admin` anlegen (E-Mail gesetzt, *Email verified* an), Passwort setzen („Keycloak-Administrator rico-admin (Realm master)"), Rolle `admin` zuweisen. Abmelden, mit dem neuen Konto anmelden, **`kcadmin` löschen**.
> 2. Realm **openCloud** → *Realm settings → Email*: Werte prüfen (Host `smtp.ionos.de`, Port `587`, From `noreply@rm-it.org`, Anzeigename `Pantheon Cloud`, StartTLS an, Authentifizierung an) → **Test connection**. Keycloak schickt die Testmail an die E-Mail-Adresse des gerade angemeldeten Admin-Kontos — die muss also gesetzt sein (Schritt 1). *Bleibt der Knopf grau („…e-mail address for the current user ()"), kennt die Konsolensitzung die Adresse nicht; neu anmelden oder überspringen — Schritt 5 ist der echte Ende-zu-Ende-Test (17.11.2026 so verlaufen).*
> 3. Realm **openCloud** → *Users* → **Add user**: Username `rico`, E-Mail (private Adresse), Vor-/Nachname → Create.
> 4. *Role mapping* → **Assign role** → Realm-Rolle **`opencloudAdmin`**.
> 5. *Credentials* → **Credential reset** → Aktionen **Update Password** und **Configure OTP** → *Send email*. Die Mail von `Pantheon Cloud <noreply@rm-it.org>` öffnen, Link folgen, Passwort setzen, Authenticator-App koppeln. — Das ist zugleich der Ende-zu-Ende-Test für Einladungen an Gäste (I.4).
> 6. Realm settings → *Login*: User registration **aus**, Forgot password **an** (Gegenprobe zur Realm-Datei).
>
> **Fortsetzungssatz:** „Konten in Keycloak angelegt, Einladungsmail kam an, weiter mit C.6." — oder die Fehlermeldung aus *Test connection*.

> **⚠️ Stolperstein 24 — ein Postfach-Passwort an drei Stellen.** Das IONOS-Passwort von `noreply@rm-it.org` steht in `affine-smtp`, in `opencloud-smtp` (OpenCloud) und — nach dem ersten Import — in der Keycloak-Datenbank. Ändert Rico das Passwort bei IONOS: beide Secrets neu erzeugen (Muster A.2 bzw. AFFiNE G.4) **und** in Keycloak unter *Realm settings → Email* eintragen. Signatur eines vergessenen Ortes: `535 Authentication credentials invalid` in den Logs der betroffenen App.

> **⚠️ Stolperstein 25 — IONOS akzeptiert nur die Postfach-Adresse als Absender.** `from`, `envelopeFrom` und `replyTo` in Keycloak sowie `NOTIFICATIONS_SMTP_SENDER` in OpenCloud müssen `noreply@rm-it.org` sein (Anzeigename frei). Eine andere Adresse endet mit `550 Sender address rejected` (AFFiNE G.3).

> **⚠️ Stolperstein 2 — Default-Rolle `opencloudGuest`.** Im Upstream-Realm bekommt jedes neue Konto per Default die Gast-Rolle — ohne persönlichen Space. Ohne explizite Rolle `opencloudAdmin`/`opencloudUser` sieht man nach dem Login einen leeren OpenCloud ohne „Meine Dateien".

> **⚠️ Stolperstein 27 — Konto erst nach der ersten Anmeldung.** Im Autoprovisioning-Modus legt OpenCloud ein Konto erst an, wenn sich die Person zum ersten Mal anmeldet. Vorher findet der Teilen-Dialog sie nicht. Reihenfolge deshalb immer: in Keycloak anlegen → Einladung → Person meldet sich einmal an → teilen (D.9, I.4).

> **⚠️ Stolperstein 28 — Konten in zwei Systemen.** Sperren oder Löschen in Keycloak verhindert die Anmeldung, das OpenCloud-Konto (mit Freigaben, App-Tokens, ggf. Speicher) bleibt aber bestehen. Endgültig entfernen: Keycloak → Users → Delete **und** OpenCloud → Administration → Benutzer → Löschen. App-Tokens vorher in OpenCloud löschen (Stolperstein 14).

> **⚠️ Stolperstein 17 — temporärer Bootstrap-Admin.** Keycloak 26 kennzeichnet `kcadmin` als temporär und warnt in der Konsole. Das dauerhafte Konto mit eigenem Passwort ist der saubere Zustand; das Passwort aus Block A ist danach nur noch für einen Neuaufbau relevant.

## C.6 — Gegenprobe *(Claude Code)*

```bash
GW=192.168.178.224
dig +short cloud.rm-it.org @192.168.178.53
# Erwartung: 192.168.178.224
```

> Das OpenCloud-Konto von `rico` entsteht erst bei der ersten Anmeldung (D.9, Stolperstein 27) — die Gegenprobe dazu steht in D.10.

### Ergebnisprotokoll Block C

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| `database keycloak` applied | true | true (Rolle ebenfalls true) |
| Issuer über HTTPS | `https://keycloak.rm-it.org/realms/openCloud` | ✅ gleich; „Realm 'openCloud' imported" (nach Fix Stolperstein 30) |
| `/realms/master` und Admin-Host über HTTP-Listener | 404 / 404 | ✅ 404 / 404; Admin über HTTPS 302 |
| Realm-Datei: Konten / Gruppen | `[0,0]` | ✅ `[0,0]`; Schlüsselmaterial `[0,0,0]`; Live-Signaturzertifikat ≠ Upstream |
| Keycloak *Test connection* | Testmail angekommen | übersprungen (Knopf grau, Stolperstein in C.5 Schritt 2); Versand über Einladung an `rico` belegt |
| Einladungsmail an `rico` (Update Password, OTP) | angekommen, nicht im Spam | ✅ angekommen, Passwort und OTP eingerichtet; Keycloak-Log ohne SMTP-Fehler |
| AdGuard-Auflösung | `192.168.178.224` | ✅ cloud, keycloak, keycloak-admin, collabora → `192.168.178.224`; FRITZ!Box-Ausnahmen eingetragen; `kcadmin` gelöscht, `rico-admin` aktiv |

---

# Block D — OpenCloud-Kern und Web-Office *(1 HALT)*

## D.1 — Eingangsprüfung

```bash
kubectl get deploy -n opencloud keycloak -o custom-columns=NAME:.metadata.name,READY:.status.readyReplicas
dig +short keycloak.rm-it.org @192.168.178.53
grep -n 'Einladungsmail an `rico`' docs/rezepte/rezept-opencloud-pantheon.md
# Erwartung: 1; 192.168.178.224; Ergebnisprotokoll C zeigt „angekommen"
```

## D.2 — PVCs (`apps/pantheon/opencloud/opencloud/pvc.yaml`)

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: opencloud-config
  namespace: opencloud
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: qnap-iscsi
  resources:
    requests:
      storage: 1Gi
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: opencloud-data
  namespace: opencloud
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: qnap-iscsi
  resources:
    requests:
      storage: __DATA_SIZE__
```

## D.3 — Konfigurationsdateien (`apps/pantheon/opencloud/opencloud/config/`)

Aus Upstream `config/opencloud/` übernehmen, was `docker-compose.yml` mountet (Teil 0.4 f): **`csp.yaml`** und **`banned-password-list.txt`** (für `OC_PASSWORD_POLICY_BANNED_PASSWORDS_LIST`). `apps.yaml` (nur Karten-App) und `proxy.yaml` (yjs/Radicale, nicht gemountet) entfallen; Companion- und Euro-Office-Einträge aus der CSP entfernen. Darin alle Upstream-Domains durch Pantheon-Hostnamen ersetzen; `connect-src` muss `https://keycloak.rm-it.org`, `frame-src` muss `https://collabora.rm-it.org` erlauben. Als `configMapGenerator` `opencloud-config-files` einbinden — der Hash-Suffix sorgt dafür, dass eine Änderung den Pod neu ausrollt.

> **⚠️ Stolperstein 21 — CSP mit falscher Domain.** Login-Weiterleitung oder Collabora-Fenster bleiben leer, die Browser-Konsole meldet „Content Security Policy". Ursache ist fast immer ein übrig gebliebener `*.opencloud.test`-Eintrag.

## D.4 — OpenCloud-Deployment (`apps/pantheon/opencloud/opencloud/deployment.yaml`)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: opencloud
  namespace: opencloud
spec:
  replicas: 1
  strategy:
    type: Recreate                       # RWO-Volumes: alter Pod muss erst loslassen
  selector:
    matchLabels:
      app: opencloud
  template:
    metadata:
      labels:
        app: opencloud
    spec:
      enableServiceLinks: false          # AFFiNE-/Paperless-Lehre: keine OPENCLOUD_*-Service-Variablen
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        runAsGroup: 1000
        fsGroup: 1000
        fsGroupChangePolicy: OnRootMismatch   # Pflicht bei 2 TB: kein rekursives chown je Start
        seccompProfile:
          type: RuntimeDefault
      hostAliases:                       # Server-zu-Server über das Gateway, nicht übers Internet
        - ip: 192.168.178.224
          hostnames:
            - cloud.rm-it.org
            - keycloak.rm-it.org
            - collabora.rm-it.org
      initContainers:
        - name: init
          # Gleicher Tag wie der Container unten — Renovate hebt beide in einem Pull Request.
          # renovate: datasource=docker depName=docker.io/opencloudeu/opencloud
          image: docker.io/opencloudeu/opencloud:9.1.1
          imagePullPolicy: IfNotPresent
          command: ["/bin/sh", "-c"]
          args:
            - |
              if [ -f /etc/opencloud/opencloud.yaml ]; then
                echo "opencloud.yaml vorhanden - init uebersprungen"
                exit 0
              fi
              exec opencloud init --insecure false   # Teil 0.4: nicht-interaktiv, Zertifikatspruefung an
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: config
              mountPath: /etc/opencloud
      containers:
        - name: opencloud
          # renovate: datasource=docker depName=docker.io/opencloudeu/opencloud
          image: docker.io/opencloudeu/opencloud:9.1.1
          imagePullPolicy: IfNotPresent
          command: ["opencloud"]
          args: ["server"]
          env:
            # --- Grundlagen, hinter TLS-terminierendem Gateway ---
            - name: OC_URL
              value: https://cloud.rm-it.org
            - name: OC_LOG_LEVEL
              value: info
            - name: OC_INSECURE
              value: "false"             # gültige Zertifikate auf allen Hostnamen (Block B)
            - name: PROXY_TLS
              value: "false"
            - name: PROXY_HTTP_ADDR
              value: 0.0.0.0:9200
            - name: PROXY_ENABLE_BASIC_AUTH
              value: "false"
            - name: PROXY_ENABLE_APP_AUTH
              value: "true"              # App-Tokens (rclone-Migration)
            - name: PROXY_CSP_CONFIG_FILE_LOCATION
              value: /etc/opencloud/csp.yaml
            # --- Externer IdP: Keycloak, Autoprovisioning ins eingebaute idm (Architekturentscheidung 3) ---
            - name: OC_EXCLUDE_RUN_SERVICES
              value: idp                 # idm läuft (Kontenverzeichnis); nur der eingebaute IdP ist aus
            - name: OC_OIDC_ISSUER
              value: https://keycloak.rm-it.org/realms/openCloud
            - name: PROXY_OIDC_ACCESS_TOKEN_VERIFY_METHOD
              value: jwt
            - name: PROXY_OIDC_REWRITE_WELLKNOWN
              value: "true"
            - name: WEB_OPTION_ACCOUNT_EDIT_LINK_HREF
              value: https://keycloak.rm-it.org/realms/openCloud/account
            - name: PROXY_AUTOPROVISION_ACCOUNTS
              value: "true"
            - name: PROXY_USER_OIDC_CLAIM
              value: sub                 # Keycloak-ID: stabil, auch wenn ein Konto umbenannt wird
            - name: PROXY_AUTOPROVISION_CLAIM_USERNAME
              value: sub
            - name: PROXY_USER_CS3_CLAIM
              value: username
            - name: PROXY_ROLE_ASSIGNMENT_DRIVER
              value: oidc
            - name: PROXY_ROLE_ASSIGNMENT_OIDC_CLAIM
              value: roles               # Realm-Rollen aus dem Client-Scope "roles" der Realm-Datei
            - name: OC_ADMIN_USER_ID
              value: ""                  # idm legt KEIN Admin-Konto an (Stolperstein 1)
            - name: SETTINGS_SETUP_DEFAULT_ASSIGNMENTS
              value: "false"
            - name: GRAPH_ASSIGN_DEFAULT_USER_ROLE
              value: "false"
            - name: GRAPH_USERNAME_MATCH
              value: none
            - name: FRONTEND_READONLY_USER_ATTRIBUTES   # Profil und Rollen werden in Keycloak gepflegt
              value: user.onPremisesSamAccountName,user.displayName,user.mail,user.passwordProfile,user.accountEnabled,user.appRoleAssignments
            # --- WOPI-Dienst collaboration im selben Prozess (Architekturentscheidung 5, wie Upstream weboffice/collabora.yml) ---
            - name: COLLABORATION_WOPI_SRC
              value: https://cloud.rm-it.org   # Proxy-Route /wopi
            - name: COLLABORATION_APP_NAME
              value: CollaboraOnline
            - name: COLLABORATION_APP_PRODUCT
              value: Collabora
            - name: COLLABORATION_APP_ADDR
              value: https://collabora.rm-it.org
            - name: COLLABORATION_APP_ICON
              value: https://collabora.rm-it.org/favicon.ico
            - name: COLLABORATION_APP_INSECURE
              value: "false"
            - name: COLLABORATION_CS3API_DATAGATEWAY_INSECURE
              value: "false"
            # --- Speicher: PosixFS (Default seit 2.0, hier explizit) ---
            - name: STORAGE_USERS_DRIVER
              value: posix
            - name: STORAGE_USERS_ID_CACHE_STORE
              value: nats-js-kv
            # --- Uploads und Freigaben ---
            - name: FRONTEND_UPLOAD_MAX_CHUNK_SIZE
              value: "10000000"          # Default 10 MB, explizit: muss unter Cloudflares 100 MB bleiben
            - name: FRONTEND_ARCHIVER_MAX_SIZE
              value: "10000000000"       # wie Upstream: Ordner bis 10 GB als ZIP herunterladen (Default 1 GiB)
            - name: OC_PASSWORD_POLICY_BANNED_PASSWORDS_LIST
              value: banned-password-list.txt   # wie Upstream, Datei aus D.3 unter /etc/opencloud
            - name: OC_DEFAULT_LANGUAGE
              value: de
            - name: IDM_CREATE_DEMO_USERS
              value: "false"             # Default, explizit (Stolperstein 1)
            - name: OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD
              value: "true"              # Default, explizit: öffentliche Links nur mit Passwort
            # --- Mail-Benachrichtigungen über IONOS (Architekturentscheidung 8) ---
            # Zusatzdienste: notifications (Mails) und collaboration (WOPI). Variablenname aus Teil 0.4 b.
            - name: OC_ADD_RUN_SERVICES
              value: notifications,collaboration
            - name: NOTIFICATIONS_SMTP_HOST
              value: smtp.ionos.de
            - name: NOTIFICATIONS_SMTP_PORT
              value: "587"
            - name: NOTIFICATIONS_SMTP_ENCRYPTION
              value: starttls
            - name: NOTIFICATIONS_SMTP_AUTHENTICATION
              value: auto
            - name: NOTIFICATIONS_SMTP_INSECURE
              value: "false"
            - name: NOTIFICATIONS_SMTP_USERNAME
              value: noreply@rm-it.org
            - name: NOTIFICATIONS_SMTP_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: opencloud-smtp
                  key: smtp-password
            # IONOS akzeptiert als Absender nur die Postfach-Adresse (Stolperstein 25).
            - name: NOTIFICATIONS_SMTP_SENDER
              value: "Pantheon Cloud <noreply@rm-it.org>"
          ports:
            - name: http
              containerPort: 9200
          startupProbe:
            httpGet:
              path: /status.php
              port: http
            periodSeconds: 10
            failureThreshold: 180        # bis 30 Min: PosixFS wärmt beim Start Caches über den ganzen Baum auf
          readinessProbe:
            httpGet:
              path: /status.php
              port: http
            periodSeconds: 15
          # Bewusst keine livenessProbe: ein Neustart mitten in einem großen Upload kostet mehr, als er hilft.
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: config
              mountPath: /etc/opencloud
            - name: data
              mountPath: /var/lib/opencloud
            - name: config-files
              mountPath: /etc/opencloud/csp.yaml
              subPath: csp.yaml
              readOnly: true
            - name: config-files
              mountPath: /etc/opencloud/banned-password-list.txt
              subPath: banned-password-list.txt
              readOnly: true
          resources:
            requests:
              memory: 768Mi
              cpu: 250m
            limits:
              memory: 3Gi
              cpu: "2"
      volumes:
        - name: config
          persistentVolumeClaim:
            claimName: opencloud-config
        - name: data
          persistentVolumeClaim:
            claimName: opencloud-data
        - name: config-files
          configMap:
            name: opencloud-config-files
```

> **Pflicht-Abgleich (Teil 0.4 b):** Claude Code vergleicht die `env`-Liste des Containers mit den Upstream-Compose-Dateien (`docker-compose.yml`, `weboffice/collabora.yml`; für die Identität `idm/external-idp.yml` ohne die `OC_LDAP_*`-Zeilen). Jede Variable, die Upstream setzt und hier fehlt (oder umgekehrt), wird entweder übernommen oder in `UPSTREAM.md` begründet. Erwartbare Unterschiede: Traefik-Labels, `INSECURE=true` (hier `false`), Service-Hostnamen.

`apps/pantheon/opencloud/opencloud/service.yaml`:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: opencloud
  namespace: opencloud
spec:
  selector:
    app: opencloud
  ports:
    - name: http
      port: 9200
      targetPort: 9200
```

## D.5 — Collabora (`apps/pantheon/opencloud/collabora.yaml`)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: collabora
  namespace: opencloud
spec:
  replicas: 1
  selector:
    matchLabels:
      app: collabora
  template:
    metadata:
      labels:
        app: collabora
    spec:
      enableServiceLinks: false
      securityContext:
        fsGroup: 1001                    # Benutzer cool im Image; liest den Prüfschlüssel (defaultMode 0440)
        seccompProfile:
          type: RuntimeDefault
      hostAliases:
        - ip: 192.168.178.224
          hostnames:
            - cloud.rm-it.org
      containers:
        - name: collabora
          # renovate: datasource=docker depName=docker.io/collabora/code
          image: docker.io/collabora/code:26.04.6.1.1
          imagePullPolicy: IfNotPresent
          env:
            - name: aliasgroup1
              value: https://cloud.rm-it.org:443   # WOPI-Host = OpenCloud selbst (Pfad /wopi)
            - name: DONT_GEN_SSL_CERT
              value: "YES"
            - name: extra_params
              value: >-
                --o:ssl.enable=false
                --o:ssl.termination=true
                --o:welcome.enable=false
                --o:admin_console.enable=false
                --o:net.frame_ancestors=cloud.rm-it.org
                --o:net.lok_allow.host[14]=cloud.rm-it.org
                --o:ssl.ssl_verification=true
                --o:home_mode.enable=true
          ports:
            - name: http
              containerPort: 9980
          startupProbe:
            httpGet:
              path: /hosting/discovery
              port: http
            periodSeconds: 10
            failureThreshold: 30
          readinessProbe:
            httpGet:
              path: /hosting/discovery
              port: http
            periodSeconds: 30
          # Rechte wie Default des offiziellen Collabora-Helm-Charts (UPSTREAM.md, Entscheidung 18.11.2026):
          # Standard-Capabilities des Containers (u. a. MKNOD, SYS_CHROOT, CHOWN, FOWNER), kein SYS_ADMIN.
          # allowPrivilegeEscalation bewusst NICHT false: coolforkit erhält seine Rechte über Datei-Capabilities.
          # Ohne SYS_ADMIN kopiert Collabora die Jail-Vorlage statt sie einzuhängen (langsamerer erster Start).
          volumeMounts:
            - name: proof-key           # fester WOPI-Prüfschlüssel; OpenCloud cached den öffentlichen Teil 12 h
              mountPath: /etc/coolwsd/proof_key
              subPath: proof_key
              readOnly: true
            - name: proof-key
              mountPath: /etc/coolwsd/proof_key.pub
              subPath: proof_key.pub
              readOnly: true
          resources:
            requests:
              memory: 512Mi
              cpu: 250m
            limits:
              memory: 2Gi
              cpu: "2"
      volumes:
        - name: proof-key
          secret:
            secretName: collabora-proof-key
            defaultMode: 0440
---
apiVersion: v1
kind: Service
metadata:
  name: collabora
  namespace: opencloud
spec:
  selector:
    app: collabora
  ports:
    - name: http
      port: 9980
      targetPort: 9980
```

| Parameter | Warum |
|---|---|
| `aliasgroup1` | Nur dieser WOPI-Host (OpenCloud selbst, Pfad `/wopi`) darf Dokumente öffnen. |
| `ssl.enable=false`, `ssl.termination=true` | TLS endet am Gateway bzw. bei Cloudflare; Collabora erzeugt trotzdem `https`-URLs. |
| `admin_console.enable=false` | Die Collabora-Admin-Konsole wäre öffentlich erreichbar — sie wird nicht gebraucht, also aus. Spart zugleich ein Admin-Passwort. |
| `net.frame_ancestors` | Collabora darf nur in OpenCloud eingebettet werden. |
| `home_mode.enable` | Für Heimnutzung vorgesehener Modus (begrenzte Verbindungen, keine Support-Hinweise). Option existiert in 26.04 (Upstream-Default `false`). |
| `net.lok_allow.host[14]`, `ssl.ssl_verification=true` | wie Upstream: Collabora darf `cloud.rm-it.org` für eingebettete Inhalte ansprechen und prüft dessen Zertifikat (gültig über `hostAliases`). |
| Rechte (kein `securityContext` am Container) | wie Default des offiziellen Collabora-Helm-Charts: Standard-Capabilities des Containers, kein `SYS_ADMIN`, `allowPrivilegeEscalation` nicht `false` (Datei-Capabilities von `coolforkit`). `baseline`-konform (Stolperstein 33). |
| Secret `collabora-proof-key` | fester WOPI-Prüfschlüssel (Rico, Block D). OpenCloud cached den öffentlichen Schlüssel 12 h und lädt bei Fehlschlag nicht neu — ein neuer Schlüssel je Neustart hieße bis zu 12 h „Dokument lässt sich nicht öffnen". |

**Secret `collabora-proof-key` (Rico, eigenes Terminal, ohne Eingabe):**

```bash
(
cd ~/k8s-cluster || exit 1
umask 077
F=apps/pantheon/opencloud/collabora-proof-key-secret.yaml
test -e "$F" && { echo "ABBRUCH: $F existiert schon"; exit 1; }
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
openssl genrsa -traditional -out "$T/proof_key" 4096 2>/dev/null || { echo "ABBRUCH: genrsa"; exit 1; }
openssl rsa -in "$T/proof_key" -pubout -out "$T/proof_key.pub" 2>/dev/null || { echo "ABBRUCH: pubout"; exit 1; }
head -1 "$T/proof_key"; head -1 "$T/proof_key.pub"
kubectl create secret generic collabora-proof-key -n opencloud \
  --from-file=proof_key="$T/proof_key" --from-file=proof_key.pub="$T/proof_key.pub" \
  --dry-run=client -o yaml > "$F"
sops --encrypt --in-place "$F" || { rm -f "$F"; echo "ABBRUCH: sops, Datei entfernt"; exit 1; }
grep -c 'ENC\[' "$F"
)
# Erwartung: -----BEGIN RSA PRIVATE KEY----- / -----BEGIN PUBLIC KEY----- / 3
```

> **⚠️ Stolperstein 33 — Collabora meldet „Bind-Mount nicht möglich".** Ohne `SYS_ADMIN` kopiert Collabora die Jail-Vorlage (`Using Bind Mounting: false`, im Serverbericht ein roter Punkt „Langsame Einrichtung des Kit-Jails mit Kopieren"). Erwartet und akzeptiert: die Dokumente sind trotzdem per Capabilities und chroot isoliert („Jedes Dokument ist sicher eingeschlossen"), Start eines Dokumentcontainers ~0,7 s. Kein Grund, `privileged` zu setzen.

## D.6 — Routen (`apps/pantheon/opencloud/httproutes.yaml`, ergänzen)

```yaml
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: opencloud
  namespace: opencloud
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
  hostnames:
    - cloud.rm-it.org
  rules:
    - timeouts:
        request: "0s"                  # Gateway API: 0s = kein Timeout (große Downloads, lange WebDAV-Transfers)
      filters:
        - type: RequestHeaderModifier   # Tunnel -> HTTP-Listener: Envoy überschreibt X-Forwarded-Proto mit http
          requestHeaderModifier:        # -> OpenCloud 308-Schleife, Keycloak-Cookies ohne Secure (Stolperstein 5).
            set:                        # Außen erzwingt Cloudflare HTTPS ("Always Use HTTPS"), am HTTPS-Listener ohnehin https.
              - name: X-Forwarded-Proto
                value: https
      backendRefs:
        - name: opencloud
          port: 9200
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: collabora
  namespace: opencloud
spec:
  parentRefs:
    - name: pantheon-gateway
      namespace: default
  hostnames:
    - collabora.rm-it.org
  rules:
    - timeouts:
        request: "0s"                  # Editier-Sitzungen laufen über langlebige WebSockets
      backendRefs:
        - name: collabora
          port: 9980
```

> **⚠️ Stolperstein 8 — Route-Timeout bei großen Dateien.** Envoy bricht eine Antwort ab, die länger dauert als das Route-Timeout — bei einem mehrere GB großen Download ist das der Normalfall, nicht die Ausnahme. Deshalb hier vorsorglich `0s` (anders als bei AFFiNE, wo es nur bei Symptomen eingebaut wird). Geprüft in D.9.

## D.7 — Renovate-Regeln

In `renovate.json` unter `packageRules` anhängen:

```json
{
  "description": "OpenCloud: nur Production-Image mit reinen X.Y.Z-Tags (nie opencloud-rolling, nie latest). init und opencloud stehen im selben Deployment und werden gemeinsam angehoben. Minor/Major nur nach Teil L.",
  "matchPackageNames": ["docker.io/opencloudeu/opencloud"],
  "allowedVersions": "/^\\d+\\.\\d+\\.\\d+$/"
},
{
  "description": "Keycloak: nur X.Y.Z. Minor/Major migrieren das DB-Schema -> On-Demand-Backup vorher (Teil L).",
  "matchPackageNames": ["quay.io/keycloak/keycloak"],
  "allowedVersions": "/^\\d+\\.\\d+\\.\\d+$/"
},
{
  "description": "Collabora CODE: mehrstellige numerische Tags, keine Varianten-Suffixe.",
  "matchPackageNames": ["docker.io/collabora/code"],
  "versioning": "loose",
  "allowedVersions": "/^\\d+(\\.\\d+)+$/"
}
```

> Stil wie die bestehenden Regeln in `renovate.json` (Umlaute in `description` als `ae`/`oe`/`ue` ausschreiben, wie bei der AFFiNE-Regel). Die Regel für Tika kommt in Block K dazu.

```bash
python3 -m json.tool renovate.json > /dev/null && echo JSON_OK
```

## D.8 — Ausrollen und prüfen

`apps/pantheon/opencloud/kustomization.yaml` um `opencloud/pvc.yaml`, `opencloud/deployment.yaml`, `opencloud/service.yaml`, `collabora.yaml` und den `configMapGenerator` `opencloud-config-files` ergänzen.

```bash
kubectl kustomize apps/pantheon/opencloud/ > /dev/null && echo BUILD_OK
grep -rn '__[A-Z_]*__' apps/pantheon/opencloud/ || echo NO_PLACEHOLDERS
O=apps/pantheon/opencloud
git add "$O/kustomization.yaml" "$O/opencloud" "$O/collabora.yaml" "$O/httproutes.yaml" renovate.json
git commit -m "feat(opencloud): deploy opencloud with collabora and mail notifications"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl rollout status deploy/opencloud -n opencloud --timeout=15m
kubectl rollout status deploy/collabora -n opencloud --timeout=10m
kubectl logs -n opencloud deploy/opencloud -c init
# Erwartung (erster Start): Ausgabe von "opencloud init" ohne Fehler. Bei späteren Starts: "init uebersprungen".
kubectl logs -n opencloud deploy/opencloud -c opencloud --since=15m | grep -iE 'notification|collaboration' | head -10
# Erwartung: Dienste notifications und collaboration gestartet; keine Zeilen mit smtp/auth-Fehlern
```

**Prüfungen:**

```bash
GW=192.168.178.224
R="--resolve cloud.rm-it.org:443:$GW --resolve collabora.rm-it.org:443:$GW"

# 1. Server antwortet, Version stimmt
curl -s $R https://cloud.rm-it.org/status.php | jq -c '{installed, productversion, version}'
# Erwartung: installed true, Version 7.2.x

# 2. OIDC-Discovery über OpenCloud umgeschrieben auf Keycloak
curl -s $R https://cloud.rm-it.org/.well-known/openid-configuration | jq -r .issuer
# Erwartung: https://keycloak.rm-it.org/realms/openCloud

# 3. WebFinger liefert den Issuer an die Apps
curl -s $R "https://cloud.rm-it.org/.well-known/webfinger?resource=https%3A%2F%2Fcloud.rm-it.org" | jq -c .
# Erwartung: Link-Eintrag mit Issuer https://keycloak.rm-it.org/realms/openCloud

# 4. Server-zu-Server: OpenCloud-Pod erreicht Keycloak über hostAliases + Gateway
kubectl exec -n opencloud deploy/opencloud -c opencloud -- \
  wget -q -O - https://keycloak.rm-it.org/realms/openCloud/.well-known/openid-configuration | head -c 120; echo
# Erwartung: Beginn eines JSON mit "issuer". Fehlt wget im Image -> Prüfung über die Logs (keine OIDC-Fehler).

# 5. Collabora-Discovery und WOPI-Route
curl -s -o /dev/null -w "%{http_code}\n" $R https://collabora.rm-it.org/hosting/discovery
curl -s -o /dev/null -w "%{http_code}\n" $R https://cloud.rm-it.org/wopi/
# Erwartung: 200; ein HTTP-Code des WOPI-Dienstes (kein 502/503, kein Verbindungsfehler)

# 6. Routen akzeptiert
kubectl get httproute -n opencloud \
  -o custom-columns=NAME:.metadata.name,ACCEPTED:.status.parents[0].conditions[0].status
```

## D.9 — ⏸ HALT: Erster Login im LAN *(Rico, ~10 Min)*

> **⏸ HALT [Rico]** — am Mac im Heimnetz, Browser:
> 1. `https://cloud.rm-it.org` → Weiterleitung zu Keycloak → `rico` + Passwort + OTP (eingerichtet in C.5) → zurück in OpenCloud.
> 2. Kontrolle: **„Meine Dateien"** vorhanden (sonst Stolperstein 2: Rolle fehlt). Oben rechts Benutzermenü → Rolle *Admin*. **Administration → Benutzer:** genau ein Eintrag `rico` — kein `admin`, keine Demo-Konten (Stolperstein 1).
> 3. **Administration → Benutzer → rico:** Kontingent **unbegrenzt** (oder mindestens `__DATA_SIZE__`). Sonst hier setzen — die Migration würde sonst am Kontingent scheitern.
> 4. **Neu → Dokument (.docx)** → öffnet sich in Collabora, Text tippen, schließen, erneut öffnen.
> 5. **Großdatei-Test:** eine Datei > 1 GB hochladen (Browser), danach wieder herunterladen. Beides muss ohne Abbruch durchlaufen.
> 6. **Benachrichtigungs-Test** mit einem Testkonto, dessen Mail über die IONOS-Weiterleitung bei dir landet:
>    - Keycloak-Administration → Realm **openCloud** → *Users* → **Add user**: Username `testgast`, E-Mail `noreply@rm-it.org`, Rolle `opencloudGuest` (Default prüfen) → *Credentials* → Passwort setzen, Temporary aus.
>    - **`testgast` meldet sich einmal an** (privates Browserfenster, `https://cloud.rm-it.org`) und wieder ab — erst danach existiert das Konto in OpenCloud (Stolperstein 27). Dabei prüfen: kein „Meine Dateien" (Gast), Benutzerliste zeigt jetzt `rico` und `testgast`.
>    - In OpenCloud einen Ordner `_test-freigabe` anlegen → *Teilen* → `testgast` → „Kann ansehen".
>    - Erwartung: Mail „… hat … mit dir geteilt" von `Pantheon Cloud <noreply@rm-it.org>` kommt über die Weiterleitung an deiner privaten Adresse an.
>    - `testgast` bleibt bis Block I für weitere Tests bestehen (in Keycloak *Enabled* aus, wenn nicht gebraucht).
>
> **Fortsetzungssatz:** „Login, Collabora, Großdatei und Benachrichtigung funktionieren, weiter mit D.10." — oder die Beobachtung, falls etwas nicht klappt.

## D.10 — Gegenprobe *(Claude Code)*

```bash
kubectl logs -n opencloud deploy/opencloud -c opencloud --since=30m | grep -ciE '"level":"(error|fatal)"'
# Erwartung: 0 oder wenige erklärbare Einträge — Zeilen bei Bedarf zeigen

# Wo liegt Ricos persönlicher Space im PosixFS-Baum? (lesend; gebraucht in Block F/G)
kubectl exec -n opencloud deploy/opencloud -c opencloud -- sh -c 'ls -la /var/lib/opencloud/storage/users/ && ls -la /var/lib/opencloud/storage/users/* | head -40'
# Erwartung: ein Verzeichnis für den persönlichen Space von rico mit der Testdatei aus D.9.
# Ergebnis als SPACE_PATH (absoluter Pfad im Container) in UPSTREAM.md notieren.
```

> **⚠️ Stolperstein 32 — `opencloud init` schreibt ein Admin-Passwort ins Log.** Der initContainer gibt `user: admin` und ein Passwort im Klartext aus (`kubectl logs … -c init`). Das Konto entsteht wegen `OC_ADMIN_USER_ID=""` nicht (Gegenprobe D.9: Benutzerliste ohne `admin`), der Wert ist also wertlos — trotzdem Init-Logs nur gefiltert lesen (`grep -viE 'password|secret'`) und nicht weitergeben.

> **⚠️ Stolperstein 34 — Keycloak zeigt geerbte Rollen nicht.** Unter *Users → Konto → Role mapping* steht nur `default-roles-opencloud`; die darin enthaltene `opencloudGuest` erscheint erst ohne den Haken *Hide inherited roles*. Maßgeblich ist *Realm settings → User registration → Default roles*. Gäste brauchen **keine** zusätzliche Zuweisung (eine doppelte schadet nicht).

> **⚠️ Stolperstein 7 — Lange Starts.** PosixFS liest beim Start den ganzen Baum. Bei leerem Volume dauert das Sekunden, nach der Migration Minuten. Darum `startupProbe` bis 30 Min und keine `livenessProbe`. Jedes Update bedeutet entsprechend längere Unterbrechung (Teil L).

### Ergebnisprotokoll Block D

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| `status.php` | installed true, 7.2.x → seit 18.11.2026 9.1.x | ✅ 9.1.1, Edition `stable` (erst 7.2.5, dann Neuinstallation 9.1.1) |
| Issuer über OpenCloud / WebFinger | Keycloak-Realm | ✅ beide `https://keycloak.rm-it.org/realms/openCloud` |
| Server-zu-Server Keycloak | JSON | ✅ JSON; Collabora-Discovery aus dem Pod 200 |
| Collabora-Discovery | 200 | ✅ 200; `/wopi/` 418 (WOPI-Dienst); Prüfschlüssel veröffentlicht, Modulus beginnt `upyshV/yvCpr` |
| Login + OTP, „Meine Dateien" | ok | ✅ (in 9.1 „Persönlich"); Administration vorhanden; Kontingent unbegrenzt |
| Collabora .docx | ok | ✅ (als `.odt` getestet); Serverbericht: 1 Alarm Bind-Mount (Stolperstein 33), Dokumentcontainer 669 ms |
| Upload/Download > 1 GB | ok | ✅ 1,2 GB Zufallsdaten, SHA-256 identisch; vorher 330 MB ok. Langsamer Editor-Aufbau während paralleler Übertragung = 2,4-GHz-WLAN des Macs, nicht Server |
| Freigabe-Mail an `testgast` (über Weiterleitung) | angekommen | ✅ angekommen, nicht im Spam; `testgast` ohne „Persönlich" (Gast) |
| `SPACE_PATH` | Pfad | `/var/lib/opencloud/storage/users/users/2c5b753a-5737-47a7-98b3-be001286b788` (Space-ID, nicht Benutzername) |
| Benutzerliste (Autoprovisioning) | `rico`, `testgast`; kein `admin` | ✅ nur `rico`, nach 5b zusätzlich `testgast`; Log: `Createhome PERMISSION_DENIED` bei Gast-Login (erwartet) |

---

# Block E — Öffentlicher Zugang und Apps *(2 HALTs)*

## E.1 — Sicherheits-Gate vor dem ersten DNS-Eintrag

Alle Punkte müssen grün sein, sonst STOPP:

```bash
GW=192.168.178.224
# 1. Keine Registrierung auf der Login-Seite
curl -s --resolve keycloak.rm-it.org:443:$GW \
  "https://keycloak.rm-it.org/realms/openCloud/protocol/openid-connect/auth?client_id=web&response_type=code&scope=openid&redirect_uri=https%3A%2F%2Fcloud.rm-it.org%2Foidc-callback.html" \
  | grep -ci 'registration'
# Erwartung: 0

# 2. Realm-Datei in Git: Registrierung aus, Brute-Force an
jq -r '[.registrationAllowed, .bruteForceProtected] | @tsv' apps/pantheon/opencloud/keycloak/opencloud-realm.json
# Erwartung: false  true

# 3. Konten = nur bewusst angelegte: Realm-Datei ohne Konten/Gruppen (C.4/4: [0,0]);
#    OpenCloud-Benutzerliste laut Ergebnisprotokoll D: rico, testgast, kein admin

# 4. Admin-Pfade über den Tunnel-Pfad gesperrt (wie C.4/2)
# 5. Öffentliche Links verlangen Passwort (Env in D.4)
kubectl get deploy opencloud -n opencloud -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD")].value}{"\n"}'
# Erwartung: true
```

## E.2 — ⏸ HALT: DNS-Routen über den Tunnel *(Rico, 2 Min)*

`cloudflared` ist für Claude Code gesperrt. Claude Code meldet das grüne Sicherheits-Gate und übergibt diesen Block:

> **⏸ HALT [Rico]** — im eigenen Terminal:
> ```bash
> for h in keycloak cloud collabora; do
>   cloudflared tunnel route dns pantheon-apps "$h.rm-it.org"
> done
> # keycloak-admin bekommt bewusst KEINEN öffentlichen Eintrag.
> ```
> Fragt `cloudflared` nach einem Login (fehlende `~/.cloudflared/cert.pem`): zuerst `cloudflared tunnel login`.
>
> **Fortsetzungssatz:** „DNS-Routen angelegt, weiter mit E.3."

> **Cloudflare-Dashboard → rm-it.org → SSL/TLS → Edge Certificates → „Always Use HTTPS": On** (seit 1.2; war aus — Keycloak-Login war von außen per `http://` unverschlüsselt erreichbar). Gilt für die ganze Zone.

> **Keine Access-Application anlegen** (Architekturentscheidung 2). Existiert durch frühere Experimente eine Access-Application für einen dieser Hostnamen, blockiert sie die Apps — in der Ausgabe von E.3 an einer Weiterleitung zu `cloudflareaccess.com` erkennbar.

## E.3 — Externe Prüfungen über die Cloudflare-Kante

Im LAN lösen die Namen auf die Gateway-IP auf. Für den Außenweg die Cloudflare-Adresse erzwingen:

```bash
CF=$(dig +short cloud.rm-it.org @1.1.1.1 | head -1); echo "$CF"
X="--resolve cloud.rm-it.org:443:$CF --resolve keycloak.rm-it.org:443:$CF"

curl -s $X https://cloud.rm-it.org/status.php | jq -c '{installed, productversion}'
curl -s $X https://keycloak.rm-it.org/realms/openCloud/.well-known/openid-configuration | jq -r .issuer
# Erwartung: installed true; https://keycloak.rm-it.org/realms/openCloud  (mit https!)

curl -s -o /dev/null -w "%{http_code}\n" $X https://keycloak.rm-it.org/realms/master/
curl -s -o /dev/null -w "%{http_code}\n" $X https://keycloak.rm-it.org/admin/
dig +short keycloak-admin.rm-it.org @1.1.1.1
# Erwartung: 404; 404; leer

# Seit 1.2: Cookies und HTTPS-Zwang (Stolperstein 5)
curl -s -D - -o /dev/null $X "https://keycloak.rm-it.org/realms/openCloud/protocol/openid-connect/auth?client_id=web&response_type=code&scope=openid&redirect_uri=https%3A%2F%2Fcloud.rm-it.org%2Foidc-callback.html" \
  | grep -i '^set-cookie' | grep -vc 'Secure'
curl -s -o /dev/null -w "%{http_code}\n" --resolve cloud.rm-it.org:80:$CF http://cloud.rm-it.org/
# Erwartung: 0 (alle Cookies mit Secure); 301
```

> **⚠️ Stolperstein 5 — `http` im Issuer über den Tunnel.** `cloudflared` spricht das Gateway per HTTP an; überschreibt Envoy `X-Forwarded-Proto` mit `http`, könnte Keycloak Cookies ohne `Secure` setzen oder in Weiterleitungen `http` verwenden. `KC_HOSTNAME` mit vollständiger `https`-URL fängt das für Issuer und Links ab. Zeigt die Prüfung oben trotzdem `http://` oder schlägt der App-Login in E.4 mit einer Cookie-Meldung fehl → STOPP. Mögliche Abhilfe (Rico entscheidet): `cloudflared` auf `https://`-Origin mit `originServerName` umstellen — dann muss aber die Admin-Route anders geschützt werden, weil der Tunnel dann am HTTPS-Listener ankommt.
>
> **Eingetreten 20.11.2026 — und schärfer als erwartet:** Cilium betreibt das Gateway mit `gateway-api-use-remote-address=true` und `gateway-api-xff-num-trusted-hops=0`; Envoy überschreibt das `X-Forwarded-Proto: https` von `cloudflared` mit `http`. Folgen: **OpenCloud** antwortet darauf mit `308` auf `https://` → Endlosschleife, von außen nicht nutzbar (`status.php` kein JSON); **Keycloak** setzt Cookies ohne `Secure` (`SameSite=Lax`). Issuer und Formular-Action waren dank `KC_HOSTNAME` korrekt `https`. **Lösung (Rico, Commit `a6216f2`):** `RequestHeaderModifier` setzt `X-Forwarded-Proto: https` an den Routen `keycloak` und `opencloud` (C.3.4, D.6) — Envoy wendet den Routenfilter nach dem Überschreiben an. Collabora braucht ihn nicht (`ssl.termination`, `discovery` liefert `https`). Verworfen: Tunnel auf den HTTPS-Listener (öffnet `/realms/master` über `keycloak-master-lan`), Trusted Hops erhöhen (clusterweit, Wartungsfenster). Zusätzlich „Always Use HTTPS" in der Zone (E.2).

## E.4 — ⏸ HALT: Geräte-Test *(Rico, ~15 Min)*

> **⏸ HALT [Rico]**
> 1. **iPhone im Mobilfunk** (WLAN aus): OpenCloud-App installieren → Server `https://cloud.rm-it.org` → Login in Keycloak (Passwort + OTP) → Dateien sichtbar. Ein **Video > 150 MB** hochladen (testet TUS-Chunking unter Cloudflares 100-MB-Grenze).
> 2. **Mac:** OpenCloud-Desktop installieren → Konto hinzufügen → **noch keinen Vollsync**: nur einen leeren Testordner synchronisieren, eine Datei hinein, im Browser kontrollieren. *(Desktop 4.0.0 auf macOS: der Assistent synchronisiert sofort den ganzen Space „Persönlich" vollständig — `virtualFilesMode=off`, keine Platzhalter. Direkt danach Einstellungen → Persönlich → ⋯ → **Ordner für Synchronisation auswählen** → nur den Testordner. Dateien direkt in der Wurzel des Space werden immer synchronisiert.)*
> 3. **Öffentlicher Link:** im Browser einen Link auf eine Testdatei erzeugen (Passwort wird verlangt) → im Mobilfunk in einem privaten Fenster öffnen → Download klappt.
> 4. Optional: in Keycloak unter *Sessions* sehen, dass Desktop und iPhone als eigene Clients angemeldet sind.
>
> **Fortsetzungssatz:** „Apps und Link funktionieren von außen, Block E abgeschlossen." — oder die Fehlermeldung.

> **⚠️ Stolperstein 9 — Uploads über 100 MB.** Cloudflare (Free) verwirft Request-Bodies über 100 MB. OpenCloud teilt Uploads per TUS in 10-MB-Stücke (D.4). `FRONTEND_UPLOAD_MAX_CHUNK_SIZE` daher nie über ~95 MB setzen.

### Ergebnisprotokoll Block E

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Sicherheits-Gate 1–5 | grün | ✅ 20.11.2026: keine Registrierung; `false true`; Realm-Datei `[0,0,0]`, Konten `rico`/`testgast`; Tunnel-Pfad 404/404/404; Link-Passwort `true`. Zusatz: Collabora-Admin extern 403 |
| DNS-Routen | `keycloak`, `cloud`, `collabora` | ✅ Cloudflare-Adressen (Rico, `cloudflared`); „Always Use HTTPS" eingeschaltet |
| Issuer über Cloudflare | `https://…` | ✅ `https://keycloak.rm-it.org/realms/openCloud` |
| `status.php` über Cloudflare | `installed true` | ⚠️→✅ zuerst 308-Schleife (Stolperstein 5), nach `a6216f2` `{"installed":true,"productversion":"9.1.1"}` |
| Keycloak-Cookies extern | `Secure` | ⚠️→✅ zuerst ohne `Secure`, nach `a6216f2` `Secure; HttpOnly; SameSite=None` |
| `/realms/master`, `/admin` extern | 404 / 404 | ✅ 404 / 404 (auch `/admin/master/console/`) |
| `keycloak-admin` öffentlich | keine DNS-Antwort | ✅ leer |
| iPhone-Login + 150-MB-Upload | ok | ✅ Login mit OTP; 206 MB über Cloudflare in 21 TUS-Stücken (40 s). Drei Versuche im Mobilfunk brachen ab (Uplink 2–13 Mbit/s, Abbruch vom Gerät, `context canceled`) — die iOS-App setzt nicht fort, sondern beginnt neu → große Dateien im WLAN hochladen |
| Desktop-Testordner | ok | ✅ Desktop 4.0.0, `macOS test` per `MKCOL`, Testdatei hochgeladen; selektive Synchronisation eingestellt (siehe E.4) |
| Öffentlicher Link mit Passwort | ok | ✅ extern zuerst `401`, nach Passwort Download `200` |

---

# Block F — Migration I: Vorbereitung und Kopie *(1 HALT)*

## F.0 — Was migriert wird — und was nicht

| Wird übernommen | Wird **nicht** übernommen | Ersatz |
|---|---|---|
| Alle Dateien und Ordner inkl. Änderungszeit | Dropbox-Freigaben und -Links | in OpenCloud neu anlegen (Block I) |
| Dateien aus in die eigene Dropbox eingebundenen geteilten Ordnern | Versionsverlauf, gelöschte Dateien, Kommentare | — (OpenCloud baut ab jetzt eigene Versionen auf) |
| Dropbox-Paper-Dokumente als Export (HTML/Markdown) | Paper als editierbare Dokumente | Export-Dateien |
| | Kamera-Upload-Einstellung am Telefon | in der OpenCloud-App prüfen (Block I) |
| | Geteilte Ordner, die **anderen** gehören, bleiben bei deren Besitzern | Inhalt wird kopiert; die Zusammenarbeit läuft künftig über eine OpenCloud-Freigabe (I.4) |

Ziel ist die **Wurzel von Ricos persönlichem Space** — die Ordnerstruktur sieht danach aus wie in Dropbox.

**Eingangsprüfung Speicher** (STOPP, wenn nicht erfüllt):

```bash
grep -n '| Freier Speicher nach 0.6 |' docs/rezepte/rezept-opencloud-pantheon.md
# Erwartung: Ist-Spalte gefüllt und >= 3,6 TB (Teil 0.6). Leer oder kleiner -> STOPP, Rico an 0.6 erinnern.
```

> **Korrektur 22.11.2026 — Schwelle während der Migration.** Die 3,6 TB gelten für den Start. Nach dem Löschen großer Daten aus OpenCloud meldet der Pool trotzdem wenig frei (22.11.: 2,7 TB), weil ext4 freie Blöcke der schlanken iSCSI-LUN erst per `fstrim` an die QNAP zurückgibt. Solange die LUN schon größer belegt war, als die Migration noch braucht, schreibt ext4 in diese Blöcke zurück, und der Pool sinkt kaum weiter. Bewertung dann: `noch zu kopieren` ≤ `bereits belegte LUN − Inhalt` → weiter; sonst STOPP. `fstrim` ist Eingangsprüfung von Block H (vor den ersten Snapshots).

## F.1 — ⏸ HALT: Zugänge für die Migration *(Rico, ~20 Min)*

> **⏸ HALT [Rico]**
>
> **1. Dropbox-App** (`https://www.dropbox.com/developers/apps` → Create app): *Scoped access*, *Full Dropbox*, Name z. B. `pantheon-migration`. Unter **Settings → OAuth 2 → Redirect URIs** `http://localhost:53682/` eintragen (sonst scheitert `rclone authorize` mit eigener App). Unter **Permissions** genau diese fünf: `account_info.read`, `files.metadata.write`, `files.content.read`, `files.content.write`, `sharing.write` → Submit (rclone 1.76.0 fragt sie bei `authorize` fest an; Dropbox lehnt die Freigabe sonst ab — Stolperstein 37). **Erst die Berechtigungen setzen, dann das Token holen.** App key und App secret im Passwortmanager ablegen.
>
> **2. OpenCloud-App-Token** (Voraussetzung: Dienst `auth-app` läuft, `OC_ADD_RUN_SERVICES` enthält `auth-app` — seit 20.11.2026 in D.4): im eigenen Terminal, der Token wird nur dort angezeigt:
> ```bash
> printf "Keycloak-ID von rico: "; read -r OC_ID; echo
> kubectl exec -n opencloud deploy/opencloud -c opencloud -- opencloud auth-app create --user-name "$OC_ID" --expiration 1440h
> ```
> **Laufzeit (seit 1.14):** 1440 h = 60 Tage, damit der Token bis zum Entscheidungstor in Block J reicht (Stolperstein 45). Bei Erneuerung im Passwortmanager das Datum vermerken.
> `--user-name` ist die **Keycloak-ID** aus Schritt 2a (Stolperstein 38). Mit `rico` antwortet 9.1.2 mit `user not found username rico` (14.12.2026).
> Im Passwortmanager ablegen als „OpenCloud – App-Token rclone-migration (rico)“.
>
> **⚠️ Stolperstein 45 — App-Token läuft ab.** Mit `--expiration 720h` war der Token nach 30 Tagen (um den 20.12.2026) ungültig; der Nachlauf in I.3a scheiterte sofort mit `webdav root '': couldn't list files: 401 Unauthorized`. Abhilfe: neuen Token erzeugen, Probe `207`, im Migrations-Secret nur die Zeile `pass = …` von `[opencloud]` ersetzen (mit `rclone obscure`), committen, Job unter neuem Namen starten.
>
> **2a. Keycloak-ID von rico** (kein Geheimnis): Keycloak-Admin-Konsole → Realm `openCloud` → Users → rico → Feld **ID**. Sie ist der WebDAV-Benutzername für App-Tokens, weil OpenCloud Konten unter `sub` anlegt (`PROXY_AUTOPROVISION_CLAIM_USERNAME=sub`, Stolperstein 38). Probe vorab: `curl -s -o /dev/null -w '%{http_code}\n' -u "ID:TOKEN" -X PROPFIND -H 'Depth: 0' https://cloud.rm-it.org/remote.php/webdav/` → `207`.
>
> **3. Testordner in Dropbox** `_opencloud-migrationstest` mit: einer Datei mit Umlauten im Namen (`Übungsliste – März.txt`), einem sehr langen Dateinamen, einer Datei > 1 GB, einem Unterordner.
>
> **4. Token holen und Secret schreiben** — als **Skriptdatei** mit `bash datei.sh` starten, nicht als Einfügeblock: Beim Einfügen frisst `read` die Folgezeilen (wie in A.2). `rclone authorize` öffnet den Browser zur Dropbox-Freigabe und gibt danach eine JSON-Zeile aus, die das Skript übernimmt:
> ```bash
> (
> cd ~/k8s-cluster || exit 1
> umask 077
> O=apps/pantheon/opencloud/migration; mkdir -p "$O"
> F="$O/opencloud-migration-secret.yaml"
> test -e "$F" && { echo "ABBRUCH: $F existiert schon"; exit 1; }
> printf "Dropbox App key: ";       read -r  DBX_KEY
> printf "Dropbox App secret: ";    read -rs DBX_SECRET; echo
> DBX_TOKEN=$(rclone authorize dropbox "$DBX_KEY" "$DBX_SECRET" 2>/dev/null | grep -o '{.*}' | tail -1)
> test -n "$DBX_TOKEN" || { echo "ABBRUCH: kein Token von rclone authorize"; exit 1; }
> printf "OpenCloud-App-Token: ";   read -rs OC_TOKEN; echo
> printf "Keycloak-ID von rico: ";  read -r  OC_USER
> OC_PASS=$(printf '%s' "$OC_TOKEN" | rclone obscure -)
> CONF=$(mktemp)
> cat > "$CONF" <<EOF
> [dropbox]
> type = dropbox
> client_id = ${DBX_KEY}
> client_secret = ${DBX_SECRET}
> token = ${DBX_TOKEN}
>
> [opencloud]
> type = webdav
> url = http://opencloud.opencloud.svc.cluster.local:9200/remote.php/webdav
> vendor = owncloud
> user = ${OC_USER}
> pass = ${OC_PASS}
> EOF
> kubectl create secret generic opencloud-migration -n opencloud \
>   --from-file=rclone.conf="$CONF" --dry-run=client -o yaml > "$F"
> rm -f "$CONF"
> unset DBX_KEY DBX_SECRET DBX_TOKEN OC_TOKEN OC_PASS OC_USER
> sops --encrypt --in-place "$F" || { rm -f "$F"; echo "ABBRUCH: sops fehlgeschlagen, Datei entfernt"; }
> grep -c 'ENC\[' "$F"
> )
> # Erwartung: >= 2
> ```
> Scheitert das Herausfiltern der Token-Zeile, `rclone authorize dropbox "$DBX_KEY" "$DBX_SECRET"` einmal ohne Filter ausführen und die Ausgabe ansehen — die JSON-Zeile steht zwischen den Markierungen `Paste the following into your remote machine`.
>
> **Fortsetzungssatz:** „Migrations-Secret liegt bereit, weiter mit F.2."

> **⚠️ Stolperstein 11 — Dropbox-Ratenlimits.** Mit der rclone-eigenen Client-ID teilt man sich das Limit mit allen rclone-Nutzern. Eine eigene App plus `--tpslimit 12` hält die Kopie stabil; `too_many_requests` im Log ist dann gelegentlich normal und wird von rclone wiederholt.

## F.2 — Skript und suspendierte CronJobs *(Claude Code)*

`apps/pantheon/opencloud/migration/script.yaml` — ConfigMap `opencloud-migration-script` mit `migrate.sh`. **Maßgeblich ist die Datei im Repository**; der ursprüngliche Entwurf dieses Abschnitts ist durch die Befunde aus F und G überholt. Stand 25.11.2026:

| `MODE` | Was | Seit |
|---|---|---|
| `probe` | `about`/`size`/`lsd` beider Seiten (F.3) | 20.11. |
| `test` | Testordner kopieren und listen (F.4) | 20.11. |
| `seed` | Vorbefüllung `/seed` (PrivateCloud, NFS nur lesend) → `opencloud:0_PRIVAT`, `--ignore-existing`, QNAP-Müll ausgeschlossen (F.4a) | 20.11., Ausschlüsse 23.11. |
| `copy` | `rclone copy dropbox: opencloud:` — **kein `sync`** (F.5) | 23.11. |
| `check` | Dropbox-Hashes per API (`hashsum`), dann jede Datei über WebDAV lesen und vergleichen (`checksum --download`) (G.3) | 23.11. |
| `repair` | wie `check`, abweichende/fehlende Dateien mit `--files-from --ignore-times` neu aus Dropbox, nur diese nachprüfen (G.4a) | 24.11. |
| `readtest` | große Dateien (`MIN_SIZE`) `PASSES`-mal über OpenCloud und NFS lesen, Abweichungen je Datei zählen — Diagnose gekippter Bits (G.4b) | 24.11. |
| `rename` | Dateinamen über 175 Byte in Dropbox und OpenCloud kürzen (Stamm auf 140 Byte, Endung bleibt), Testordner aus F.4 löschen, Kontrolle zählt verbleibende Namen — Grenze des Off-site-Backups (H.3, Stolperstein 41). In Dropbox nur Kontrolle: die App darf nicht schreiben | 30.11. |

Gemeinsam: `--tpslimit 12` (nur Dropbox), `--retries 10`, `--low-level-retries 20`, **`--timeout 1h`** (Stolperstein 39), Ausschluss eines gelöschten Altordners (`X_PRIV`/`X_ROOT`). Listen mit Dateipfaden entstehen nur im Pod (`/work`), nie im Repository (öffentlich).

`apps/pantheon/opencloud/migration/cronjobs.yaml` — suspendierte CronJobs, je `MODE` einer (`migration-probe`, `-test`, `-seed`, `-copy`, `-check`, `-repair`, `-readtest`, `-rename`), identisch bis auf Name, `MODE` und die Zusätze für `seed`/`readtest` (NFS-Volume, siehe F.4a). Vorlage `migration-copy`:

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: migration-copy
  namespace: opencloud
spec:
  schedule: "0 4 1 1 *"              # ohne Bedeutung: suspendiert, nur per --from ausgelöst
  suspend: true
  concurrencyPolicy: Forbid
  jobTemplate:
    spec:
      backoffLimit: 1
      ttlSecondsAfterFinished: 1209600   # 14 Tage: Logs bleiben für die Auswertung lesbar
      template:
        spec:
          restartPolicy: Never
          securityContext:
            runAsNonRoot: true
            runAsUser: 1000
            runAsGroup: 1000
            seccompProfile:
              type: RuntimeDefault
          containers:
            - name: rclone
              # renovate: datasource=docker depName=docker.io/rclone/rclone
              image: docker.io/rclone/rclone:__RCLONE_TAG__
              imagePullPolicy: IfNotPresent
              command: ["/bin/sh", "/script/migrate.sh"]
              env:
                - name: MODE
                  value: copy
                - name: TEST_DIR
                  value: _opencloud-migrationstest
              securityContext:
                allowPrivilegeEscalation: false
                capabilities:
                  drop: ["ALL"]
              volumeMounts:
                - name: secret
                  mountPath: /secret
                  readOnly: true
                - name: script
                  mountPath: /script
                  readOnly: true
                - name: work
                  mountPath: /work
              resources:
                requests:
                  memory: 256Mi
                  cpu: 100m
                limits:
                  memory: 2Gi
          volumes:
            - name: secret
              secret:
                secretName: opencloud-migration
            - name: script
              configMap:
                name: opencloud-migration-script
            - name: work
              emptyDir: {}
```

**Kein Daten-Volume für `migration-check`.** Der ursprüngliche Plan (PVC `opencloud-data` lesend zusätzlich einhängen, `podAffinity`) scheitert an Trident: Das iSCSI-Gerät wird pro Pod direkt eingehängt, ein zweiter Mount desselben ext4-Geräts endet mit `already mounted` (exit 32), auch lesend. Die Prüfung läuft deshalb über WebDAV (G.3, Stolperstein 12).

> **⚠️ Stolperstein 10 — rclone braucht eine beschreibbare Config.** Der Dropbox-Zugang besteht aus einem kurzlebigen Access-Token und einem Refresh-Token. rclone erneuert das Access-Token während des Laufs und will es in die Config zurückschreiben. Ein schreibgeschützt gemountetes Secret führt dann zu Fehlermeldungen beim Speichern; darum kopiert das Skript die Config zuerst nach `/work`.

> **Warum vier CronJobs statt einem mit Parameter?** `kubectl create job --from=cronjob/…` übernimmt die Vorlage unverändert; Umgebungsvariablen lassen sich dabei nicht überschreiben. Vier kleine Vorlagen bleiben deklarativ und ohne Commit pro Lauf.

```bash
# kustomization.yaml: migration/script.yaml, migration/cronjobs.yaml, migration/opencloud-migration-secret.yaml
kubectl kustomize apps/pantheon/opencloud/ > /dev/null && echo BUILD_OK
grep -rn '__[A-Z_]*__' apps/pantheon/opencloud/ || echo NO_PLACEHOLDERS
O=apps/pantheon/opencloud
git add "$O/migration" "$O/kustomization.yaml"
git commit -m "feat(opencloud): add suspended rclone migration jobs from dropbox"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl get cronjob -n opencloud
# Erwartung: alle migration-*-CronJobs, SUSPEND True (Stand 25.11.: sieben)
```

## F.3 — Bestandsaufnahme

```bash
kubectl create job -n opencloud --from=cronjob/migration-probe mig-probe-1
kubectl wait -n opencloud --for=condition=complete job/mig-probe-1 --timeout=60m
kubectl logs -n opencloud job/mig-probe-1
# Erwartung: Gesamtgröße und Dateizahl von Dropbox; Liste der Hauptordner;
#            "about opencloud:" ohne Kontingent-Grenze (oder Grenze > Dropbox-Größe)
```

**STOPP**, wenn die Dropbox-Größe > 80 % von `__DATA_SIZE__` ist (PVC zu klein → bei `allowVolumeExpansion: true` PVC-Erweiterung als eigener Commit vorschlagen, sonst Rico entscheidet) oder `opencloud:` nicht erreichbar ist (Stolperstein 22).

> **⏸ Offene Entscheidung (Rico, 19.11.2026): Vorbefüllung aus PrivateCloud?** Der HBS-3-Spiegel *PrivateCloud* auf der QNAP (1,34 TB) enthält einen Großteil des Dropbox-Bestands. Idee: zuerst per LAN aus PrivateCloud nach OpenCloud kopieren, danach über die Dropbox-API nur fehlende und geänderte Dateien holen — spart bis zu ≈ 1,3 TB Download (≈ 12–24 h Hintergrundlaufzeit). Ein Internet-Upload fällt in keiner Variante an.
>
> **Messung vor der Entscheidung (nur lesend, Claude Code):**
> 1. Dateianzahl und Größe von PrivateCloud gegen die Bestandsaufnahme oben (Dropbox).
> 2. Stichprobe von ≈ 100 Dateien aus verschiedenen Hauptordnern: Größe **und Änderungszeit** in PrivateCloud gleich Dropbox? (rclone erkennt das Delta über Größe + Änderungszeit; stimmen die Zeiten nicht, lädt Schritt ② trotzdem alles neu.)
> 3. Anteil der Dropbox-Dateien, die in PrivateCloud fehlen oder abweichen (`rclone check --size-only` auf Ordnerebene).
>
> **Bewertung:** Änderungszeiten stimmen **und** > 1 TB deckungsgleich → Vorbefüllung als neuer Schritt F.4a (PrivateCloud **nur lesend** per NFS in einen Job einhängen, Kopie nach OpenCloud, danach F.5 als Delta mit `rclone sync`, damit in Dropbox gelöschte Altdateien nicht in OpenCloud bleiben). Sonst: direkter Weg wie geplant (Architekturentscheidung 6). In beiden Fällen prüft G.3 jede Datei gegen den Dropbox-Inhalts-Hash — die Herkunft einer Datei ändert den Nachweis nicht.
>
> **Fortsetzungssatz:** „Vorbefüllung ja" oder „direkter Weg".
>
> **Ergebnis 20.11.2026:** PrivateCloud ist ein Spiegel von **`0_PRIVAT`** (nicht der ganzen Dropbox): 71 412 Dateien / 1454 GB in Dropbox, davon **71 154 mit gleicher Größe und Änderungszeit (1453,9 GB)**, 3 mit anderer Änderungszeit, der Rest (< 0,2 GB) fast nur 8.3-Kurznamen, die QTS über SMB anzeigt (über NFS stimmen die Namen). Entscheidung Rico: **Vorbefüllung ja** → F.4a.

## F.4 — Testkopie

```bash
kubectl create job -n opencloud --from=cronjob/migration-test mig-test-1
kubectl wait -n opencloud --for=condition=complete job/mig-test-1 --timeout=60m
kubectl logs -n opencloud job/mig-test-1 | tail -30
# Erwartung: alle Testdateien übertragen; lsl zeigt Größen und Änderungszeiten wie in Dropbox

kubectl exec -n opencloud deploy/opencloud -c opencloud -- \
  ls -la --time-style=full-iso "<SPACE_PATH>/_opencloud-migrationstest"
# Erwartung: Umlaut-Name korrekt, langer Name vorhanden, 1-GB-Datei mit voller Größe,
#            Änderungszeiten = Dropbox (nicht "heute")
```

> **⚠️ Stolperstein 22 — Interner WebDAV-Weg verweigert.** Antwortet `opencloud:` mit 401: App-Auth nicht aktiv (`PROXY_ENABLE_APP_AUTH`) oder falscher Benutzername. Mit 404/Weiterleitung: `/remote.php/webdav` wird nicht wie erwartet bedient — dann in der Config `url = https://cloud.rm-it.org/remote.php/webdav` und im CronJob `hostAliases` (cloud.rm-it.org → Gateway-IP) verwenden. Die Änderung ist ein Commit (CronJob) plus Rico-Änderung am Secret → **STOPP**, Rico informieren.

## F.4a — Vorbefüllung aus PrivateCloud *(seit 20.11.2026)*

Voraussetzung (Rico, QTS): Freigabeordner PrivateCloud → Berechtigungen → **NFS-Hostzugriff** → `192.168.178.0/24`, **schreibgeschützt** (wie die Paperless-Freigaben). Prüfen: `showmount -e 192.168.178.42` zeigt `/PrivateCloud`.

Manifeste: `migration/seed-nfs.yaml` (PV/PVC `privatecloud-seed-ro`, **doppelt schreibgeschützt**: `mountOptions: [ro]` und `readOnly: true` am Volume) und CronJob `migration-seed` (`MODE=seed`).

```bash
kubectl create job -n opencloud --from=cronjob/migration-seed mig-seed-2
kubectl wait --for=condition=Ready pod -l job-name=mig-seed-2 -n opencloud --timeout=5m
kubectl logs -n opencloud job/mig-seed-2 --tail=5
```

**Verlauf 20.–23.11.2026:**

| Lauf | Ergebnis |
|---|---|
| `mig-seed-1` | ~28 MiB/s im LAN; nach 1 Tag **Schleife**: Uploads großer Disk-Images (17–129 GB) liefen in rclones 5-Minuten-Timeout, wurden bis zu 20-mal wiederholt und füllten Papierkorb (1,6 TB) und Upload-Reste (826 GB); PVC 93 % voll. Job von Rico gelöscht. Stolperstein 39. |
| Aufräumen (22.11.) | Der betroffene Ordner (Demo-VMs eines früheren Arbeitgebers, 865 GB, seit 2019 unverändert) wurde auf Ricos Entscheidung **in Dropbox, PrivateCloud und OpenCloud gelöscht** und ist in allen Modi ausgeschlossen. Papierkorb geleert; die Upload-Reste verschwanden erst nach einem Neustart von OpenCloud (`uploads sessions --clean` hing ohne Wirkung). |
| `mig-seed-2` | `--timeout 1h`; **447 GiB, ~65 700 Dateien in 6 h 45 min, 0 Fehler am Ende** (5 × `computed checksum does not match` im ersten Durchgang, im Wiederholungsversuch fehlerfrei — rückblickend erstes Zeichen von Stolperstein 40) |
| `mig-seed-3` | Wiederherstellung nach versehentlich geleertem Papierkorb (F.5): `--ignore-existing`, `INFO`-Log je Datei → **13 Dateien zurück, 0 Fehler, 7 min** |

> **QNAP-Müll ausschließen:** `.streams/**` (Ablage der macOS-Dateiattribute aus SMB, ~3 450 Dateien), `.smbdelete*`, `~$*` (Office-Sperrdateien), dazu `@Recycle`, `@__thumb`, `.DS_Store`. Ohne diese Ausschlüsse wollte F.5 sie wieder löschen.

> **Desktop-Client während der Migration pausieren.** OpenCloud Desktop 4.0.0 synchronisiert unter macOS jeden neuen Hauptordner vollständig auf den Mac (keine Platzhalter, Abfrage für große Ordner nicht gefunden). Bis Block I: Menüleiste → ⋯ → **Synchronisation anhalten**.

## F.5 — Vollkopie starten

```bash
kubectl create job -n opencloud --from=cronjob/migration-copy mig-copy-1
sleep 60 2>/dev/null || true
kubectl get pods -n opencloud -l job-name=mig-copy-1
kubectl logs -n opencloud job/mig-copy-1 --tail=5
```

> `sleep` ist in manchen Claude-Code-Umgebungen gesperrt — dann stattdessen `kubectl wait --for=condition=Ready pod -l job-name=mig-copy-1 -n opencloud --timeout=5m`.

Claude Code beendet den Block mit einer **Hochrechnung** aus der ersten Statistikzeile (Übertragungsrate → voraussichtliche Dauer) und dem Hinweis, Block G nach Abschluss zu starten. Fortschritt jederzeit: `kubectl logs -n opencloud job/mig-copy-1 --tail=3`.

> **Wiederaufsetzbar:** Bricht der Job ab (Node-Neustart, Netz), einfach `mig-copy-2` aus derselben Vorlage starten. `rclone copy` überspringt Dateien mit gleicher Größe und Änderungszeit.

> **Korrektur 23.11.2026 — `copy` statt `sync`.** Der erste Entwurf nach der Vorbefüllung nutzte `rclone sync` für `0_PRIVAT` (mit `--max-delete 1000`). `mig-copy-1` brach zweimal an der Löschgrenze ab: Löschen wollte er außer QNAP-Müll vor allem **Dokumente, die nur auf PrivateCloud lagen** (Reisedokumente, in Dropbox nie angekommen). `copy` löscht nie; überschriebene Fassungen landen im OpenCloud-Papierkorb. Was in Dropbox gelöscht wurde, bleibt in OpenCloud — das ist hier gewollt.

> **Aufräumen nie über die Weboberfläche mischen.** Beim Löschen von `.streams`, Wiederherstellen und Papierkorb-Leeren in einem Durchgang wurde der Papierkorb vor der Wiederherstellung geleert (F.4a, `mig-seed-3`). Solche Schritte als Job oder Befehl, einzeln, mit Prüfung vor jedem unumkehrbaren Schritt.

**Verlauf:** `mig-copy-2` (23.11.2026, 12:13–17:48 Uhr): **373,4 GiB, 24 756 Dateien, 5 h 34 min, ~13–19 MiB/s, 0 Fehler am Ende** (5 Dateien aus einer dreiminütigen Dropbox-Störung `failed to open source object` im Wiederholungsversuch durch). OpenCloud-Volume danach 926 GB (32 %).

> **⚠️ Stolperstein 37 — Dropbox-Berechtigungen.** rclone 1.76.0 fragt bei `authorize` fest `account_info.read`, `files.metadata.write`, `files.content.read`, `files.content.write`, `sharing.write` an. Fehlt eine davon in der App, lehnt Dropbox die Freigabe ab. Die Jobs lesen trotzdem nur.

> **⚠️ Stolperstein 38 — App-Token: Benutzer = Keycloak-ID.** Mit Autoprovisioning über `sub` heißt das Konto intern wie die Keycloak-ID. `user = rico` ergibt `401`, ebenso die interne OpenCloud-Konto-ID. Dasselbe gilt für `opencloud auth-app create --user-name`. Ohne laufenden Dienst `auth-app` gibt es gar keine App-Tokens.

> **⚠️ Stolperstein 39 — Upload-Schleife bei großen Dateien.** Nach einem PUT von mehreren GB antwortet OpenCloud erst nach Minuten. Mit rclones Standard-`--timeout 5m` bricht der Client ab, wiederholt (bis zu 20-mal) und jede abgebrochene Fassung bleibt als Upload-Rest oder Papierkorb-Eintrag liegen. Gegenmittel `--timeout 1h`; Upload-Reste und Papierkorb nach großen Läufen prüfen.

> **⚠️ Stolperstein 40 — Gekippte Bits durch den QNAP-Speicher.** Einzelne Bits kippen beim Schreiben und Lesen (≈ 1 je 35 GiB), unbemerkt, weil QNAP-RAM ohne ECC und ext4 ohne Datenprüfsummen. Erste Anzeichen waren `computed checksum does not match` beim Hochladen. Jede große Datenbewegung braucht eine Hash-Prüfung; Prüfsummenfehler sind ein Hardware-Warnsignal, kein „vorübergehender Fehler“. Diagnose in G.4b. **Behoben 29.11.2026:** Arbeitsspeicher der QNAP auf einen Riegel (8 GB, innerhalb der Spezifikation) reduziert; danach Lesetest 0/0 und vollständige Prüfung ohne Abweichung (G.4b, Abschluss).

### Ergebnisprotokoll Block F

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Dropbox gesamt (Größe / Dateien) | ≈ `DROPBOX_GB` | ✅ 1,687 TiB (1855 GB) / 96 168 Dateien (20.11.); Kontingent 2,0 TiB. Nach Löschung des Altordners ≈ 990 GB |
| Kontingent OpenCloud | unbegrenzt | ✅ keine Grenze gemeldet |
| Zugang OpenCloud (WebDAV) | `207` | ❌→✅ `401` mit `user = rico`; Benutzer = Keycloak-ID, dazu `auth-app` eingeschaltet (Stolperstein 38) |
| PrivateCloud gegen Dropbox → Entscheidung Vorbefüllung | — | ✅ 71 154 von 71 412 Dateien in `0_PRIVAT` deckungsgleich → **Vorbefüllung ja** |
| Testkopie: Umlaute, langer Name (211 Zeichen), 1,18 GB, Unterordner, mtime | ok | ✅ alle; MD5 der Großdatei am Ziel = Original; 24,7 MiB/s |
| Vorbefüllung (`mig-seed-2`) | Fehler 0 | ✅ 447 GiB / ~65 700 Dateien, 6 h 45 min, 0 (nach Wiederholung) |
| Vollkopie (`mig-copy-2`) / Hochrechnung | — | ✅ 373,4 GiB / 24 756 Dateien, 5 h 34 min, 0 Fehler |
| Speicher | ≥ 3,6 TB frei | ⚠️ 5,3 TB beim Start; 2,7 TB nach Löschung (fehlendes `fstrim`), bewertet nach Korrektur F.0 → weiter |

---

# Block G — Migration II: Abschluss und Inhaltsprüfung *(Claude Code, ohne HALT)*

## G.1 — Eingangsprüfung

```bash
kubectl get job -n opencloud -l 'job-name' -o custom-columns=NAME:.metadata.name,COMPLETE:.status.succeeded,FAILED:.status.failed | grep mig-copy
kubectl logs -n opencloud job/<letzter mig-copy> --tail=15
# Erwartung: succeeded=1; letzte Statistik mit "Errors: 0" (oder wenige, aufgelistete)
```

Läuft der Job noch → kein STOPP, sondern Bericht mit aktuellem Stand und Ende des Blocks.

## G.2 — Delta-Lauf

```bash
kubectl create job -n opencloud --from=cronjob/migration-copy mig-copy-delta
kubectl wait -n opencloud --for=condition=complete job/mig-copy-delta --timeout=12h
kubectl logs -n opencloud job/mig-copy-delta --tail=10
# Erwartung: (nahezu) 0 übertragen, Errors 0 — Dropbox und OpenCloud sind deckungsgleich
```

## G.3 — Inhaltsprüfung per Dropbox-Hash

```bash
kubectl create job -n opencloud --from=cronjob/migration-check mig-check-2
kubectl wait -n opencloud --for=condition=complete job/mig-check-2 --timeout=24h
kubectl logs -n opencloud job/mig-check-2 | sed -n '/== Zusammenfassung ==/,$p'
```

Ablauf im Job: `rclone hashsum dropbox dropbox: … --output-file /work/dropbox.sum` (nur Metadaten, ~10–20 Min), dann `rclone checksum dropbox /work/dropbox.sum opencloud: --download --one-way --checkers 8` — jede Datei wird über WebDAV gelesen und der Dropbox-Hash selbst berechnet. ~923 GiB bei ~60–98 MiB/s ≈ 3–4 h; nichts aus dem Internet.

> **⚠️ Stolperstein 12 — kein gemeinsamer Hash (korrigiert 23.11.2026).** `rclone check dropbox: opencloud:` vergleicht nur Größen — Dropbox hat einen eigenen Hash-Typ, WebDAV liefert SHA1/MD5. Der ursprüngliche Ausweg (Daten-PVC lesend in den Prüf-Job einhängen) funktioniert mit Trident nicht (`already mounted`, F.2). Lösung: Dropbox-Hashes aus der API holen und über WebDAV mit `checksum --download` prüfen. Das prüft zugleich den echten Lesepfad der Clients.

## G.4 — Bewertung

| Befund | Bewertung |
|---|---|
| `fehlt` = 0, `abweichend` = 0, `Fehler` = 0 | ✅ Migration inhaltlich vollständig |
| Abweichungen nur bei Paper-Exporten (`.paper`, `.html`, `.md` aus Paper) | ✅ erklärbar — Exporte haben keinen Dropbox-Hash; Stichprobe öffnen |
| `fehlt` > 0 | erneuten `migration-copy`-Lauf starten, danach G.3 wiederholen; bleibt es → STOPP mit Liste |
| `abweichend` > 0 außerhalb von Paper | STOPP mit Liste (mögliche Ursache: Datei in Dropbox während der Kopie geändert — oder gekippte Bits, G.4a/G.4b) |

## G.4a — Reparatur abweichender Dateien *(seit 24.11.2026)*

```bash
kubectl create job -n opencloud --from=cronjob/migration-repair mig-repair-1
kubectl wait -n opencloud --for=condition=complete job/mig-repair-1 --timeout=14h
kubectl logs -n opencloud job/mig-repair-1 | grep -E 'Zusammenfassung|gleich:|fehlt:|abweichend:|Fehler:|Neu zu|Nachprüfung'
```

Der Job prüft vollständig wie G.3, überträgt abweichende und fehlende Dateien mit `--files-from --ignore-times --no-traverse` neu aus Dropbox und prüft nur diese erneut. Die alte Fassung jeder Datei landet im OpenCloud-Papierkorb. Erwartung: Nachprüfung 0 abweichend.

## G.4b — Diagnose gekippter Bits *(24.11.2026)*

`mig-check-2` fand **64 Dateien mit abweichendem Hash** bei 0 fehlenden und 0 Fehlern — nur große Dateien (Raw-Fotos, WAV, Videos, Disk-Images), aus der Vorbefüllung wie aus dem Dropbox-Download. An zwei Dateien belegt: jeweils **genau ein Bit gekippt**, dauerhaft gespeichert, Quelle (PrivateCloud und Dropbox) korrekt. Stolperstein 40.

| Schritt | Ergebnis |
|---|---|
| Verdacht 1: Arbeitsspeicher von `talos-5tn-o10` (Migrationspfad lief dort) | Postgres-Primary umgezogen, Node per cordon/drain geleert, `memtester 11G 5` als privilegierter Pod: **5 Durchläufe, 0 Fehler** → entlastet |
| `mig-repair-1` auf `talos-hi4-31w` | volle Prüfung 55 abweichend (19 davon **neu**, 42 der 64 diesmal unauffällig); 55 neu übertragen; Nachprüfung **6 weiterhin abweichend** |
| Gegenprobe einer „neuen“ Datei | dreimal gelesen, Hash jedes Mal korrekt → die Prüfung selbst hatte falsch gelesen |
| `readtest` (3 Durchläufe, Dateien ≥ 500 MB in `0_PRIVAT`, je ~175 GiB) | OpenCloud 2/5/5, **NFS direkt 3/8/7** Abweichungen, fast immer andere Dateien; nur 1 Datei in 3/3 (beim Reparieren falsch geschrieben) |

**Befund:** Bits kippen beim Schreiben **und** Lesen, über iSCSI **und** NFS, auf verschiedenen Nodes → Ursache in der QNAP. Wahrscheinlich ihr Arbeitsspeicher: 2 × 8 GB ohne ECC, selbst nachgerüstet, außerhalb der Spezifikation (TS-453B: höchstens 8 GB). ext4 auf mdraid hat keine Datenprüfsummen; es fällt nur durch die Hash-Prüfung auf. Rate ≈ ein Bit je 35 GiB.

**Abschluss (29./30.11.2026).** Im Wartungsfenster 29.11.2026 wurde der Arbeitsspeicher der QNAP auf einen Riegel (8 GB) reduziert; die QNAP lief dabei einmal neu an. Danach:

| Schritt | Ergebnis |
|---|---|
| `mig-readtest-riegel-a` (1 Durchlauf, 217 Dateien ≥ 500 MB, ~350 GiB) | OpenCloud 0, NFS 0 Abweichungen (24.11.: 2–8 je Weg und Durchlauf). Die Datei, die am 24.11. in 3/3 Durchläufen abwich, ist gleich |
| `mig-repair-2` (volle Prüfung, Neuübertragung, Nachprüfung; 3 h 39 min) | 95 351 gleich, 0 fehlen, **4 abweichend**, 0 Fehler. Davon 1 Datei in Dropbox seit der Kopie geändert (App-Datenbank), 3 große Dateien (zwei Videos, ein Disk-Image < 500 MB) beim Schreiben im November verfälscht. Alle 4 neu übertragen, Nachprüfung 4/4 gleich |
| `mig-check-3` (G.3 vollständig, 3 h 12 min) | **95 355 gleich, 0 fehlen, 0 abweichend, 0 Fehler** |

**Neubewertung von `mig-repair-1`:** Die meisten Abweichungen vom 23./24.11. waren Lesefehler. Mit 16 GB hielt die QNAP große Dateien im Lese-Cache, ein dort gekipptes Bit wurde bei jedem Durchlauf erneut ausgeliefert; daher die eine Datei in 3/3 Durchläufen, die nach dem Neustart gleich ist. Dauerhaft falsch auf der Platte lagen nur wenige Dateien (3 von 95 355), die `mig-repair-2` aus Dropbox ersetzt hat. Die Listen aus `mig-check-2` und `mig-repair-1` sind deshalb als Befund über einzelne Dateien nicht belastbar; maßgeblich ist `mig-check-3`. Die alten Fassungen der neu übertragenen Dateien liegen im OpenCloud-Papierkorb (Aufräumen in J.1).

**Für Block I:** Apps, die ihre Daten in Dropbox ablegen (z. B. eine Passwort-Datenbank), ändern Dateien laufend. Bis zur Umstellung in Block I weicht eine solche Datei bei jeder Prüfung ab; das ist eine Änderung, kein Bitfehler.

### Ergebnisprotokoll Block G

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Vollkopie: Dauer, Fehler | —, 0 | ✅ `mig-copy-2` 5 h 34 min, 0 (Block F) |
| Delta: übertragen | ≈ 0 | ✅ `mig-copy-delta` 0 B, 0 Fehler, 15 min (23.11.) |
| Check: gleich / fehlt / abweichend / Fehler | n / 0 / 0 / 0 | ❌ `mig-check-2` (23./24.11.): 95 291 / 0 / **64** / 0 von 95 355 Dropbox-Hashes |
| Reparatur: neu übertragen / Nachprüfung abweichend | — / 0 | ⚠️ `mig-repair-1` (24.11.): 55 / **6** — Ursache QNAP-Speicher (G.4b) |
| Lesetest OpenCloud / NFS (3 × ~175 GiB) | 0 / 0 | ❌ 12 / 18 (24.11.) |
| Lesetest nach Speichertest OpenCloud / NFS (1 × ~350 GiB) | 0 / 0 | ✅ 0 / 0 (`mig-readtest-riegel-a`, 29.11.) |
| Reparatur 2: abweichend / neu übertragen / Nachprüfung abweichend | wenige / — / 0 | ✅ `mig-repair-2` (29.11.): 4 / 4 / 0 |
| Abschluss: gleich / fehlt / abweichend / Fehler | n / 0 / 0 / 0 | ✅ `mig-check-3` (30.11.): 95 355 / 0 / 0 / 0 |

---

# Block H — Backup *(1 HALT)*

## H.1 — Bestandsaufnahme *(Claude Code)*

> **Eingangsprüfung (seit 1.3):** G.4 abgeschlossen (Hash-Prüfung 0 abweichend, nach dem Speichertest der QNAP). Und **vor den ersten Snapshots `fstrim` auf der OpenCloud-LUN** (privilegierter Einmalschritt mit Rico; der Namespace `opencloud` erlaubt keine Privilegien): Nach den Löschungen in F.4a hält die LUN ~2,5 TB, die OpenCloud nicht mehr nutzt. Ohne `fstrim` frieren Snapshots diese Blöcke ein und die Snapshot-Reserve wird falsch berechnet.

```bash
# PVC -> PV -> QNAP-LUN-Name (für die Snapshot-Planung)
for p in opencloud-data opencloud-config; do
  pv=$(kubectl get pvc -n opencloud "$p" -o jsonpath='{.spec.volumeName}')
  printf "%-18s %s %s\n" "$p" "$pv" "$(kubectl get pv "$pv" -o jsonpath='{.spec.csi.volumeAttributes.internalName}')"
done

# Verzeichnisse auf dem Daten-PVC -> Ausschlüsse festlegen
kubectl exec -n opencloud deploy/opencloud -c opencloud -- sh -c 'du -sh /var/lib/opencloud/* 2>/dev/null'
# Erwartung: storage (groß), daneben z. B. idm, thumbnails, search, nats. idm NIE ausschließen (Konten, Architekturentscheidung 3).
# Ausschließen: Thumbnails (neu erzeugbar) und laufende Uploads (storage/users/uploads o. ä.) — tatsächliche Namen notieren.
```

Claude Code nennt Rico im HALT die zwei LUN-Namen.

## H.2 — ⏸ HALT: Off-site-Ziel und Snapshots *(Rico, ~20 Min)*

> **⏸ HALT [Rico]**
>
> **1. Hetzner Storage Box → Sub-Account anlegen** (`u620152-sub3`), Basisverzeichnis z. B. `opencloud-backup`, **SSH-Support und externe Erreichbarkeit an**. Freien Speicher der Box notieren (Bestand ≈ `DROPBOX_GB` + Archiv).
>
> **2. Schlüssel und Passwörter** (eigenes Terminal):
> ```bash
> ssh-keygen -t ed25519 -N "" -C "pantheon-opencloud-offsite" -f ~/.ssh/id_ed25519_hetzner_opencloud
> cat ~/.ssh/id_ed25519_hetzner_opencloud.pub | ssh -p 23 u620152-sub3@u620152.your-storagebox.de install-ssh-key
> ssh -p 23 -i ~/.ssh/id_ed25519_hetzner_opencloud -o PasswordAuthentication=no u620152-sub3@u620152.your-storagebox.de ls
> # Erwartung: Login OHNE Passwortabfrage (Paperless-Lehre: sonst ist die Key-Auth nicht wirklich aktiv)
>
> CRYPT1=$(openssl rand -hex 32); CRYPT2=$(openssl rand -hex 32)
> echo "crypt password:  $CRYPT1"; echo "crypt password2: $CRYPT2"
> # -> BEIDE jetzt sicher verwahren (außerhalb von Pantheon und OpenCloud). Ohne sie ist die Off-site-Kopie nicht lesbar.
> ```
>
> **3. Secret schreiben:**
> ```bash
> cd ~/k8s-cluster
> B=apps/pantheon/opencloud/backup; mkdir -p "$B"
> P1=$(printf '%s' "$CRYPT1" | rclone obscure -); P2=$(printf '%s' "$CRYPT2" | rclone obscure -)
> {
>   cat <<EOF
> apiVersion: v1
> kind: Secret
> metadata:
>   name: opencloud-offsite
>   namespace: opencloud
> type: Opaque
> stringData:
>   rclone.conf: |
>     [storagebox]
>     type = sftp
>     host = u620152.your-storagebox.de
>     user = u620152-sub3
>     port = 23
>     key_file = /work/id_ed25519
>     shell_type = none
>     md5sum_command = none
>     sha1sum_command = none
>
>     [offsite]
>     type = crypt
>     remote = storagebox:opencloud
>     password = ${P1}
>     password2 = ${P2}
>   id_ed25519: |
> EOF
>   sed 's/^/    /' ~/.ssh/id_ed25519_hetzner_opencloud
> } > "$B/opencloud-offsite-secret.yaml"
> sops --encrypt --in-place "$B/opencloud-offsite-secret.yaml"
> unset CRYPT1 CRYPT2 P1 P2
> grep -c 'ENC\[' "$B/opencloud-offsite-secret.yaml"
> # Erwartung: >= 2
> ```
>
> **4. QNAP → Speicher & Snapshots** → für die zwei von Claude Code genannten LUNs: **Snapshot-Zeitplan täglich, Aufbewahrung 14 Tage**. Snapshot-Reserve im Pool prüfen.
>
> **Fortsetzungssatz:** „Off-site-Secret und Snapshots eingerichtet, weiter mit H.3."

> **⚠️ Stolperstein 13 — Ziel nie die Wurzel des Sub-Accounts.** `remote = storagebox:opencloud` zeigt auf ein **Unterverzeichnis**. Ein `sync` auf die Wurzel löscht dort alles, was nicht in der Quelle liegt — inklusive `.ssh/authorized_keys` (Paperless, 33 Tage unbemerkt).

## H.3 — Off-site-Backup als Sidecar *(Claude Code)*

> **Abweichung vom Entwurf (30.11.2026, Variante A, Entscheidung Rico).** Der Entwurf sah einen CronJob mit eigenem Pod und `podAffinity` vor. Trident hängt ein iSCSI-Volume aber nicht in einen zweiten Pod ein (`already mounted`, wie bei `migration-check` in F.2). Das Backup läuft deshalb als **Sidecar `offsite` im OpenCloud-Pod** und liest die Volumes dort nur lesend mit. **Maßgeblich sind die Dateien im Repository**; hier steht, was sie tun und warum.

| Datei | Inhalt |
|---|---|
| `apps/pantheon/opencloud/backup/opencloud-offsite-secret.yaml` | Secret `opencloud-offsite` aus H.2 (`rclone.conf`, `id_ed25519`), SOPS |
| `apps/pantheon/opencloud/backup/script.yaml` | ConfigMap `opencloud-offsite-script`: `schalter`, `loop.sh`, `takt.sh`, `offsite.sh` |
| `apps/pantheon/opencloud/opencloud/deployment.yaml` | Container `offsite` (`docker.io/rclone/rclone:1.76.0`), Volumes `offsite-secret`, `offsite-script`, `offsite-work` (emptyDir), Annotation `pantheon.rm-it.org/config-revision` |
| `renovate.json` | Regel für rclone in diesem Deployment: nur nach Freigabe im Dependency Dashboard, Label `opencloud-restart` (ein Tag-Bump startet OpenCloud neu und bricht einen Lauf ab) |

**Ablauf im Sidecar.** `loop.sh` ruft jede Minute `takt.sh` auf. `takt.sh` liest den Schalter, startet einen fälligen Lauf im Hintergrund (nie zwei gleichzeitig) und schreibt Statuszeilen mit `==` ins Log. Der erste Lauf beginnt direkt nach dem Start des Containers, danach täglich um `RUN_AT=01:17` (UTC, = 02:17 MEZ, vor Paperless). Die ConfigMap ist als Verzeichnis eingehängt (kein `subPath`): Schalter, `takt.sh` und `offsite.sh` wirken ohne Neustart. Nur eine Änderung an `loop.sh` braucht einen Neustart über die Annotation `config-revision`.

**An-/Aus-Schalter** (Schlüssel `schalter` in der ConfigMap, `an`/`aus`, per Commit und Push): `aus` beendet einen laufenden rclone-Prozess etwa 1–2 Minuten nach dem Flux-Abgleich und startet keinen neuen; `an` setzt einen angehaltenen Lauf sofort fort, rclone überträgt nur, was noch fehlt. Im Erstlauf zweimal benutzt (Ergebnisprotokoll). Vor Wartungsfenstern ausschalten (Stolperstein 15).

**`offsite.sh`, Modus `backup`:**
- `rclone sync /data offsite:data --links`: `--links` sichert die symbolischen Links in `storage/metadata` (Spaces, Freigaben) als `.rclonelink`-Dateien; ohne die Option überspringt rclone sie.
- **Ausschlüsse** (H.1): `/thumbnails/**`, `/storage/users/uploads/**`, `/nats/**` (ändert sich im Sekundentakt, baut eine neue Instanz selbst auf), `/search/**` (Suchindex, H.5), `/storage/users/users/*/.Trash/**` und `/storage/users/users/*/.oc-tmp/**`, seit 22.12.2026 ebenso `/storage/users/projects/*/.Trash/**` und `/storage/users/projects/*/.oc-tmp/**` für Projekt-Spaces (Papierkorb und laufende Uploads; decken OpenCloud und die QNAP-Snapshots ab). Ohne sie endete jeder Lauf mit Fehlern — und `rclone sync` löscht nach Fehlern am Ziel nichts.
- `--backup-dir offsite:archive/<Tag>/data`, `--transfers 4 --checkers 4` (die Storage Box erlaubt 10 Verbindungen), `--bwlimit "07:00,4M 22:30,off"` (UTC; tagsüber 4 MiB/s).
- `rclone sync /config offsite:config` (ohne `lost+found`).
- **Archiv nach dem Namen des Tagesordners aufräumen** (älter als 30 Tage → `rclone purge`), nicht mit `--min-age` (Stolperstein 42).
- Am Ende `last-success` lokal und bei Hetzner.

**Dateinamen.** Die Umgebungsvariable `RCLONE_CONFIG_OFFSITE_FILENAME_ENCODING=base64` überschreibt die Voreinstellung base32 des crypt-Remotes: 175 statt 143 Byte Klartext je Name (Stolperstein 41). Dateinamen über 175 Byte hat `migration-rename` (F.2) in OpenCloud gekürzt; in Dropbox benennt Rico sie von Hand um (die Dropbox-App hat nur Leserechte), Kontrolle mit demselben Job.

> **Konsistenz.** Laut OpenCloud-Doku braucht ein konsistentes Backup einen Stopp oder Snapshot. Das Off-site-Backup bleibt crash-konsistent (Architekturentscheidung 7); die vollständige Kopie liefern die QNAP-Snapshots.

```bash
# Prüfung nach jeder Änderung
kubectl kustomize apps/pantheon/opencloud/ > /dev/null && echo BUILD_OK
kubectl get pod -n opencloud -l app=opencloud                # Erwartung: 2/2 Running
kubectl logs -n opencloud deploy/opencloud -c offsite --tail=5 | grep -v 'host key'
# Erwartung: "== Lauf beginnt …" bzw. "== Schalter AUS …"; alle 15 Minuten eine Statuszeile
kubectl exec -n opencloud deploy/opencloud -c offsite -- ps -o pid,args
# Erwartung bei laufendem Backup: "rclone sync /data offsite:data …"
```

> **Laufzeit Erstlauf (gemessen).** Upload nachts ~6,35 MiB/s (≈ 53 Mbit/s), tagsüber gebremst 4 MiB/s → ~400 GiB pro Tag. Dazu kommen ~108 000 leere `.mlock`-Dateien neben den Nutzerdateien, die über SFTP je einen eigenen Schreibvorgang brauchen (~1 300 pro Minute, gut 1 h am Ende des Erstlaufs). Die „ETA" in rclones Statuszeile taugt nicht, solange rclone noch zählt; der Gesamtwert wächst dann mit.

## H.4 — Restore-Probe

```bash
kubectl exec -n opencloud deploy/opencloud -c offsite -- env MODE=verify sh /script/offsite.sh 2>&1 | grep -v 'host key'
# Erwartung: "letzter Erfolg: <Datum>", Ordner archive/config/data, RESTORE_CONFIG_OK, RESTORE_DATA_OK
```

Die Probe vergleicht nur Hashes, ohne Inhalte auszugeben: `/config/opencloud.yaml` und die erste Datei über 1 MiB unter `storage` (Papierkorb und laufende Uploads ausgenommen). Findet sie keine Datei, bricht sie mit `RESTORE_DATA_KEINE_DATEI` ab (Stolperstein 43).

## H.5 — Wiederherstellungs-Stufen (beschrieben, im Ernstfall anwenden)

| Szenario | Weg |
|---|---|
| Einzelne Datei versehentlich gelöscht | OpenCloud-Papierkorb; sonst QNAP-Snapshot (LUN klonen, Datei herausholen) oder `offsite:archive/<Tag>/data/…` |
| Datei-Version gestern | OpenCloud-Versionen; sonst `offsite:archive/<Tag>` |
| Daten-LUN defekt, QNAP lebt | QNAP-Snapshot zurückrollen (OpenCloud vorher auf 0 skalieren) → vollständig inkl. Freigaben |
| QNAP verloren | Neue Instanz nach diesem Rezept; `offsite:config` nach `/etc/opencloud` und `offsite:data/idm` nach `/var/lib/opencloud/idm` (gleicher Stand wie die Config — Konten behalten ihre IDs), Keycloak-DB per Barman; Dateien aus `offsite:data` mit `--links` in den Space-Pfad kopieren (`.rclonelink` → Links), OpenCloud starten → **Assimilation**. Suchindex danach neu aufbauen (`opencloud search index`, Unterbefehl wie in K.3 prüfen). Freigaben und Versionen sind verloren, Dateien vollständig. |

> Zum Zurückspielen braucht das crypt-Remote dieselbe Einstellung `filename_encoding = base64` wie beim Sichern, sonst findet rclone keine Datei.

> **⚠️ Stolperstein 41 — crypt-Namen über SFTP.** Die Storage Box erlaubt 255 Byte je Name. rclone crypt mit der Voreinstellung base32 schafft damit 143 Byte Klartext, mit base64 175 Byte; längere Namen scheitern mit `SSH_FX_BAD_MESSAGE`. base32768 hilft hier nicht: seine Zeichen belegen in UTF-8 je 3 Byte. Darum base64 und vorher überlange Namen kürzen (`migration-rename`). Ein Wechsel der Kodierung macht alles bereits Hochgeladene unlesbar → altes Ziel löschen und neu beginnen (30.11.2026).

> **⚠️ Stolperstein 42 — `--backup-dir` behält das Änderungsdatum.** Verschobene Dateien tragen ihr altes mtime. Ein Aufräumen mit `rclone delete --min-age 30d` (Entwurf) hätte sie am selben Tag gelöscht. Deshalb nach dem Datum im Namen des Tagesordners aufräumen.

> **⚠️ Stolperstein 43 — busybox-`find` kennt kein `-size +1M`.** Im rclone-Image ist `find` von busybox. Mit `+1M` fand die Restore-Probe keine Datei, und `rclone cat offsite:data/` begann, das ganze Backup herunterzuladen (03.12.2026, nach ~10 min abgebrochen, nur gelesen). Größe in 512-Byte-Blöcken angeben (`-size +2048`) und bei leerem Ergebnis abbrechen.

### Ergebnisprotokoll Block H

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| `fstrim` auf der Daten-LUN | Blöcke freigegeben | ✅ 30.11.: 2 156 660 318 208 Byte; Pool frei 3,5 → 5,1 TB; vorher keine Snapshots der LUN |
| LUN-Namen (2) | — | ✅ `opencloud-data` = `trident-pvc-d1c8aadf-c918-488e-8c32-fa5a4ce8d4bd`, `opencloud-config` = `trident-pvc-797413c9-9273-4425-a790-e946cc7b2a79` |
| QNAP-Snapshot-Zeitpläne | täglich, 14 Tage | ✅ beide LUNs (Rico, 30.11.) |
| Off-site-Secret | `ENC[` | ✅ `rclone.conf`, `id_ed25519` (Sub-Account `u620152-sub3`) |
| Sidecar ausgerollt | 2/2 Running | ✅ 30.11. (`e3e8c33`, Renovate-Regel `18a47d1`) |
| Erste Läufe | ohne Fehler | ❌ → korrigiert 30.11.: Links übersprungen (`9cbab00`), nats/search-Fehler, überlange Namen und Papierkorb (`d0a99f2`, base64, Stolperstein 41); `migration-rename`: 3 Namen in OpenCloud gekürzt, Kontrolle 0 (`mig-rename-1`); Teil-Upload mit base32 bei Hetzner gelöscht |
| Kontrolle Dropbox nach Handumbenennung | Namen über 175 Byte: 0 | ✅ `mig-rename-3` (03.12.): 96 166 Dateien, Dropbox 0, OpenCloud 0, nichts umbenannt. Vorher `mig-rename-2` (30.11.) zweimal an `Error (504)` von Dropbox gescheitert, nichts verändert |
| An-/Aus-Schalter | wirkt in 1–2 Minuten | ✅ `e9033c6`; aus/an je 3×, Lauf jedes Mal sauber angehalten und fortgesetzt |
| Erstlauf | „Lauf fertig" | ✅ Start 30.11. 15:50 UTC (nach 7 min angehalten), 30.11. 22:01 UTC → 03.12. 13:40 UTC, netto ~58 h, zweimal pausiert, ~998 GiB (371 + 337 + 290); 2 × `connection reset by peer` (Storage Box), folgenlos |
| Zweiter Lauf | kurz | ✅ 03.12. 13:41–13:44 UTC, 64 KiB, ohne Fehler; nächster Lauf 04.12. 01:17 UTC |
| `last-success` bei Hetzner | vorhanden | ✅ `2026-12-03T13:44:52Z` |
| Restore-Probe Config / Daten | OK / OK | ✅ OK / OK (03.12.; Datei mit 115 MiB). Erster Versuch an Stolperstein 43 gescheitert, korrigiert in `bdcf4b5` und wiederholt |

---

# Block I — Umstieg *(2 HALTs)*

> **Vor Block I (seit 1.3, entschieden 04.12.2026):** Gemeint ist der **OpenCloud-Desktop-Client** auf dem Mac (nicht Dropbox). Desktop 4.0.0 kennt auf macOS keine Platzhalter und lädt jeden ausgewählten Ordner vollständig (~1 TB gesamt). Rico arbeitet wie bisher bei Dropbox: **keine Ordner synchronisieren**, Dateien bei Bedarf im Browser oder in den Apps öffnen bzw. herunterladen. Im Client bleiben alle Ordner abgewählt (Einstellungen → Persönlich → ⋯ → *Ordner für Synchronisation auswählen*); synchronisiert werden nur die Dateien direkt in der Wurzel von „Persönlich" (Stand 04.12.2026: 2 Testdateien, 24 KiB). Die Synchronisation ist seit F.4a angehalten.

## I.1 — ⏸ HALT: Dropbox einfrieren *(Rico, ~10 Min)*

> **⏸ HALT [Rico]**
> 1. **Mac:** Dropbox-Client **pausieren und beenden** (Autostart aus). Ab jetzt nichts mehr in Dropbox ablegen.
> 2. **Telefon:** Dropbox-Kamera-Upload **aus**.
> 3. Bandkollegen kurz informieren, dass bestehende Dropbox-Links in den nächsten Tagen durch OpenCloud-Links ersetzt werden.
> 4. **Apps mit Dropbox als Sync-Ziel** (Liste aus Teil 0, `DROPBOX_APPS`) bis zur Umstellung in I.3 nur noch lesen, nichts mehr darin ändern. Sonst fehlt die Änderung in der Schlusskopie, oder sie weicht in der Schlussprüfung ab.
>
> **Fortsetzungssatz:** „Dropbox ist eingefroren, Schlusskopie starten."

## I.2 — Schlusskopie und Prüfung *(Claude Code)*

```bash
kubectl create job -n opencloud --from=cronjob/migration-copy mig-copy-final
kubectl wait -n opencloud --for=condition=complete job/mig-copy-final --timeout=12h
kubectl logs -n opencloud job/mig-copy-final --tail=5
kubectl create job -n opencloud --from=cronjob/migration-check mig-check-final
kubectl wait -n opencloud --for=condition=complete job/mig-check-final --timeout=24h
kubectl logs -n opencloud job/mig-check-final | sed -n '/== Zusammenfassung ==/,$p'
# Erwartung wie G.4: fehlt 0, abweichend 0 (außer erklärbaren Paper-Exporten)
```

## I.3 — ⏸ HALT: Geräte umstellen und Freigaben *(Rico, 30–60 Min)*

> **⏸ HALT [Rico]**
> 1. **Mac — OpenCloud-Desktop:** prüfen, dass unter *Ordner für Synchronisation auswählen* **kein Ordner** angehakt ist (auch der Testordner aus E.4 nicht), dann Synchronisation fortsetzen. Erwartung: Es kommen nur die Dateien aus der Wurzel von „Persönlich" auf den Mac. Alles Weitere bei Bedarf über `https://cloud.rm-it.org` (Download einzeln oder als ZIP, Office direkt im Browser).
> 2. **Telefon — OpenCloud-App:** falls eine automatische Foto-Übertragung angeboten wird, einrichten; sonst als offenen Punkt notieren.
> 3. **Freigaben für Bandkollegen** neu anlegen — je nach Fall:
>    - *Öffentlicher Link* (mit Passwort, optional Ablaufdatum) auf den Ordner — für gelegentliches Teilen.
>    - *Gastkonto* — kein eigener Speicher, sieht nur, was geteilt wird, kann die Apps nutzen — für dauerhafte Zusammenarbeit. Anlage und Anleitung zum Weiterschicken: **I.4**.
>    - **Bandordner, der bisher über die QNAP-Cloud geteilt wird:** Umzug nach **I.3a**, nicht einfach freigeben.
> 4. Alte Dropbox-Links an den Stellen ersetzen, wo sie verwendet wurden.
> 5. **Apps mit Dropbox als Sync-Ziel** (Liste aus Teil 0, `DROPBOX_APPS`) auf OpenCloud (WebDAV) oder einen anderen Ort umstellen. Je App ein eigener App-Token (wie F.1 Schritt 2, Ablauf 1 Jahr: `--expiration 8760h`, Erneuerung vormerken). Zugang: Server `cloud.rm-it.org`, HTTPS, Port 443, Pfad `/remote.php/webdav/…`, Benutzer = Keycloak-ID. Die App auf den **migrierten Ordner** zeigen lassen, in dem ihre Datei schon liegt (gleicher Stand wie Dropbox, Schluss-Check I.2), nicht auf einen neuen Ordner. Erst ein Gerät umstellen und den neuen Zeitstempel der Datei in OpenCloud prüfen, dann die übrigen. Token am iPhone nicht abtippen, sondern über die gemeinsame Zwischenablage vom Mac einsetzen; ein falsches Zeichen ergibt nur „Authentifizierung fehlgeschlagen" (im Proxy-Log `401`).
>    - **SafeInCloud:** Pfad `/remote.php/webdav/Apps/Safe In Cloud` (Ablage der Dropbox-Anbindung, Datei `SafeInCloud.db`, nie verschieben oder umbenennen). Mac: *Tools → Configure Cloud → Another cloud → Custom*. iPhone: gleich in der Nachfolge-App „Safe" einrichten (*vorhandene Cloud-Datenbank → Another cloud → Custom*, Feld *Lokaler Pfad*); die Lizenz von SafeInCloud 1 wird nicht übernommen. Test: Eintrag am Mac anlegen, am iPhone löschen, am Mac verschwunden. Danach iOS-Autofill auf Safe umstellen; die alte App bleibt einige Tage als Rückfall und wird spätestens vor Block J gelöscht.
> 6. **App-Token `rclone-migration` noch nicht löschen** — er wird für einen eventuellen Nachlauf bis zum Entscheidungstor gebraucht. Vorher seine Laufzeit prüfen (Stolperstein 45).
> 7. `testgast` aus D.9 in Keycloak deaktivieren (*Enabled* aus) oder löschen, Ordner `_test-freigabe` entfernen.
>
> **Fortsetzungssatz:** „Umstieg erledigt."

> **⚠️ Stolperstein 26 — Dropbox-Ordner auf dem Mac sind nicht unbedingt lokal.** Die Dropbox-App auf macOS legt Dateien unter `~/Library/CloudStorage/Dropbox` ab; „Nur online"-Dateien sind dort nur Platzhalter. Hat Dropbox außerdem **Schreibtisch, Dokumente oder Downloads** gesichert („Dropbox Backup"), liegen diese Mac-Ordner faktisch in Dropbox. Wer die Dropbox-App deinstalliert, bevor diese Ordner zurück auf den Mac geholt sind, sieht sie leer. In Block J deshalb erst *Dropbox → Einstellungen → Backups* beenden (Dateien zurück auf den Mac), dann deinstallieren. Der Inhalt ist unabhängig davon über die Migration in OpenCloud.

## I.3a — Bandordner von der QNAP-Cloud umziehen *(Rico + Claude Code, seit 1.7)*

**Ausgangslage (09.12.2026):** Die Band arbeitet in einem Ordner auf der QNAP, geteilt über die QNAP-Cloud. Ein HBS-3-Auftrag *Two-way Sync* gleicht ihn täglich mit einem Dropbox-Ordner ab; über diesen Weg ist der Bandordner mit der Migration in OpenCloud angekommen. Weil der Auftrag weiterläuft, kommen Änderungen der Band seit dem Einfrieren (I.1) zwar in Dropbox an, aber nicht mehr in OpenCloud. Ziel: Die OpenCloud-Freigabe löst die QNAP-Freigabe ab; der Bandordner in OpenCloud ist danach der Arbeitsordner.

> **Seit 1.13: Freigabe an die Gruppe, Konten nicht abwarten.** Geteilt wird mit der Gruppe `band`, nicht mit einzelnen Personen. Wer später in die Gruppe kommt, sieht die Ordner automatisch. Darum muss niemand außer einem ersten Mitglied vor dem Einfrieren ein Konto haben.

1. **Gruppe vorbereiten (Rico):** Gruppe `band` anlegen und mindestens ein Gastkonto nach I.4, Schritt 1 aufnehmen (die Person hat sich einmal angemeldet, Stolperstein 27). Weitere Konten können später folgen. **Noch nichts freigeben.**
2. **Stichtag** festlegen: ab dann wird nicht mehr auf der QNAP gearbeitet. Eine Rückmeldung der ganzen Band ist dafür nicht nötig.
3. **Am Stichtag (Rico):**
   1. QNAP-Freigabe des Bandordners auf *nur lesen* setzen.
   2. *HBS 3 → Synchronisieren →* Auftrag des Bandordners → **Jetzt synchronisieren**, Ergebnis *Erfolgreich* abwarten.
   3. Den Auftrag danach **deaktivieren** (nicht löschen).
   4. Fortsetzungssatz: „Bandordner eingefroren, Nachlauf starten."
4. **Nachlauf (Claude Code):** wie I.2 mit `mig-copy-nachlauf` und `mig-check-nachlauf`. Erwartung: fehlt 0, abweichend 0. `copy` übernimmt **keine Löschungen und Umbenennungen** der Band seit der Migration; solche Reste in OpenCloud räumt Rico oder die Band von Hand auf.
5. **Freigeben (Rico):** Bandordner in OpenCloud mit der Gruppe `band` teilen (I.4, Schritt 2), dazu den zweiten Bandordner, der nur in Dropbox lag (kein HBS-Auftrag, mit I.2 schon vollständig in OpenCloud). Anleitung aus I.4, Schritt 3, verschicken.
6. **Spätere Mitglieder (Rico):** Konto nach I.4, Schritt 1, nach der ersten Anmeldung in die Gruppe `band` aufnehmen. Eine eigene Freigabe ist nicht nötig. Bis dahin können diese Mitglieder auf der QNAP nur lesen. Muss jemand in der Zwischenzeit etwas hochladen, hilft ein öffentlicher Link mit Passwort und Ablaufdatum (I.4, Tabelle „Welcher Weg wann?“).
7. Die QNAP-Freigabe bleibt bis Block J lesbar als Rückfall; entfernt wird sie in Block J.

## I.4 — Gäste: Konto anlegen, teilen, Anleitung weiterschicken *(Rico, je Gast ~5 Min)*

Kein Claude-Code-Schritt, sondern Ricos Vorgehen für jede Person, die dauerhaft mitarbeitet. Auch nach Block J jederzeit wiederholbar.

**Welcher Weg wann?**

| Fall | Weg | Gast braucht |
|---|---|---|
| Einmalig etwas schicken oder einsammeln (Mitschnitt an den Tontechniker, Fotos vom Gig) | Öffentlicher Link mit Passwort und Ablaufdatum; Berechtigung „nur ansehen", „nur hochladen" oder „bearbeiten" | nur einen Browser |
| Gemeinsamer Bandordner, Dateien sollen sich auf Handy/Rechner abgleichen | Gastkonto + Freigabe des Ordners | Konto, optional App |

**1. Konto anlegen und einladen** — `https://keycloak-admin.rm-it.org/admin/` (nur im Heimnetz), Realm **openCloud**:
1. *Users → Add user:* Username (z. B. Vorname, klein), **E-Mail (Pflicht)**, Vor- und Nachname → *Create*.
2. *Role mapping:* Rolle **`opencloudGuest`** (ist im Upstream-Realm Default — prüfen, dass keine andere OpenCloud-Rolle zugewiesen ist).
3. *Credentials* → **Credential reset** → Aktion **Update Password** → *Send email*. Der Gast bekommt eine Mail von `Pantheon Cloud <noreply@rm-it.org>` mit einem Link (72 h gültig), über den er sein Passwort selbst setzt. Rico kennt das Passwort nie.
4. Zwei-Faktor **nicht** erzwingen. Wer möchte, richtet es selbst im Konto ein (Anleitung unten, Schritt 5).

> **Erst anmelden, dann teilen (Stolperstein 27):** OpenCloud legt das Konto erst bei der ersten Anmeldung an. Vorher findet der Teilen-Dialog den Gast nicht. Also: Einladung schicken → Gast setzt sein Passwort und meldet sich einmal unter `https://cloud.rm-it.org` an → dann Schritt 2. Wer sofort etwas braucht, bekommt bis dahin einen öffentlichen Link.

> Ist der Link abgelaufen: Schritt 3 wiederholen. Kommt die Mail nicht an: Spam-Ordner des Gasts; Rico prüft in Keycloak *Realm settings → Email → Test connection*.

**2. Ordner teilen** — in OpenCloud am Ordner (z. B. `Band`) → *Teilen* → Namen des Gasts suchen → Berechtigung **„Kann bearbeiten"** (hoch- und herunterladen, umbenennen, löschen) oder **„Kann ansehen"** → *Teilen*. OpenCloud schickt dem Gast dazu eine Benachrichtigung von `noreply@rm-it.org`.

> Teilt man einen Ordner mit mehreren Gästen, lohnt eine Gruppe: *OpenCloud → Administration → Gruppen* (liegt im eingebauten Verzeichnis `idm`) → Gruppe `band` anlegen, Gäste hinzufügen, den Ordner einmal mit der Gruppe teilen. Neue Mitglieder sehen dann automatisch alles.

**3. Anleitung schicken** — Text zum Kopieren (per Messenger oder Mail):

```text
Hi! Unser Bandordner liegt ab jetzt auf meiner eigenen Cloud statt in Dropbox.
So kommst du ran:

1. Erste Anmeldung (am besten am Rechner)
   - Du bekommst eine Mail von "Pantheon Cloud" (noreply@rm-it.org).
     Falls nicht: bitte im Spam-Ordner nachsehen.
   - Link in der Mail öffnen (gilt 3 Tage) und ein eigenes Passwort setzen
     (am besten lang und zufällig).
   - Danach https://cloud.rm-it.org öffnen und einmal anmelden.
     Erst dann kann ich dir den Ordner freigeben - sag mir kurz Bescheid.

2. Im Browser
   - Links auf "Mit mir geteilt" (bzw. "Freigaben") klicken
   - Dort liegt der Bandordner
   - Herunterladen: Datei anklicken oder mehrere markieren -> "Herunterladen"
   - Hochladen: Dateien einfach ins Browserfenster ziehen
     (auch große Aufnahmen, die werden stückweise übertragen)

3. Am Handy (iPhone oder Android)
   - App "OpenCloud" aus dem App Store bzw. Play Store installieren
   - Server: cloud.rm-it.org
   - Anmelden mit Benutzername und deinem neuen Passwort
     (die Anmeldung öffnet sich kurz im Browser, danach bleibst du angemeldet)

4. Am Rechner mit automatischem Abgleich (wie früher Dropbox)
   - "OpenCloud Desktop" für Windows/macOS/Linux von https://opencloud.eu installieren
   - Server: https://cloud.rm-it.org, anmelden wie am Handy
   - Den Bandordner zum Synchronisieren auswählen
   - Danach liegt er wie ein normaler Ordner auf deinem Rechner

5. Optional: zweiter Faktor für mehr Sicherheit
   - https://keycloak.rm-it.org/realms/openCloud/account öffnen
   - "Kontosicherheit" -> "Anmeldung" -> Authenticator-App einrichten

Passwort vergessen? Auf der Anmeldeseite auf "Passwort vergessen?"
klicken - du bekommst eine Mail von noreply@rm-it.org.
Auf Mails von dieser Adresse bitte nicht antworten, sondern mir direkt schreiben.
Bitte die Zugangsdaten nicht weitergeben - wer dazukommen soll,
bekommt einen eigenen Zugang.
```

> **Antworten an `noreply@`:** Die IONOS-Weiterleitung schickt sie an Ricos private Adresse — es geht nichts verloren, aber der Hinweis im Text spart Umwege.

**Gast entfernen** (z. B. Bandwechsel): *Keycloak → Users → Gast → Enabled aus* (sofort keine Anmeldung mehr), danach in OpenCloud die Freigaben bzw. die Gruppenmitgliedschaft entfernen. Hat der Gast App-Tokens erzeugt, diese in OpenCloud löschen (Stolperstein 14). Konto erst löschen, wenn sicher ist, dass er nicht zurückkommt — **in beiden Systemen**: Keycloak → Users → Delete und OpenCloud → Administration → Benutzer → Löschen (Stolperstein 28).

### Ergebnisprotokoll Block I

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Schlusskopie übertragen | wenige/0 Dateien | ✅ 08.12.2026: `mig-copy-final` Complete nach 15 Min, 215,554 KiB übertragen, 0 Fehler |
| Schluss-Check fehlt / abweichend | 0 / 0 | ✅ 08.12.2026: `mig-check-final` Complete nach 3 h 9 min; gleich 95 348, fehlt 0, abweichend 0, Fehler 0 |
| Desktop, Telefon umgestellt | ok | ✅ Desktop 09.12.2026: kein Ordner synchronisiert (Variante 2), Wurzel leer · Telefon: OpenCloud-App angemeldet, automatische Foto-Übertragung bewusst nicht genutzt (Rico, 21.12.2026) |
| Apps mit Dropbox-Sync umgestellt | Liste aus Teil 0 abgearbeitet | SafeInCloud ✅ 14.12.2026: Mac und iPhone (neue App „Safe“) über WebDAV, beide Richtungen am Zeitstempel von `SafeInCloud.db` geprüft, Autofill umgestellt · Obsidian nicht betroffen (17.12.2026: Vaults in iCloud, kein Sync, keine Plugins) |
| Freigaben neu angelegt | Liste | ✅ 23.12.2026: Außer der Band gab es keine Dropbox-Links (Rico); die Band hat bisher die QNAP-Freigabe genutzt, Dropbox-Links nur für Downloads von Externen. Neu anzulegen sind nur die Freigaben aus I.3a. |
| Bandordner umgezogen (I.3a): Nachlauf fehlt / abweichend, Freigabe an Gruppe `band` | 0 / 0, ok | ✅ eingefroren 23.12.2026. `mig-copy-nachlauf` ❌ `401` (Token abgelaufen, Stolperstein 45) → `mig-copy-nachlauf-2` Complete nach 15 Min, 213,257 KiB, 0 Fehler. `mig-check-nachlauf` Complete nach 3 h 17 min (24.12.): gleich 95 348, fehlt 0, abweichend 0, Fehler 0. Beide Bandordner am 25.12. mit der Gruppe `band` geteilt („Kann bearbeiten“); weitere Mitglieder folgen über die Gruppe |
| Erster Gast: Einladungsmail, Passwort selbst gesetzt, Freigabe-Mail | ok | ✅ Einladungsmail ohne Fehler, Gast hat Passwort selbst gesetzt und sich angemeldet (Anzeige *User Light*), Freigabe-Mail über die Gruppe `band` angekommen (Rico, 25.12.2026) |
| Testreste (I.3 Schritt 7) | `testgast` deaktiviert, `_test-freigabe` entfernt | ✅ 23.12.2026: `testgast` in Keycloak *Disabled*; `_test-freigabe` gab es nicht mehr (mit der Neuinstallation am 18.11. entfallen), spätere Testdateien seit 07.12. im Papierkorb |

---

# Block J — Dropbox-Ablösung (Entscheidungstor) *(Rico entscheidet)*

**Erst wenn alle Punkte erfüllt sind:**

| # | Bedingung | Nachweis |
|---|---|---|
| 1 | ≥ 30 Tage Alltag nur mit OpenCloud, ohne Rückgriff auf Dropbox | Ricos Einschätzung |
| 2 | Off-site-Backup ≥ 7 Nächte in Folge erfolgreich | `kubectl logs -n opencloud deploy/opencloud -c offsite \| grep '== Lauf'` / `last-success` |
| 3 | Restore-Probe grün (H.4), höchstens 7 Tage alt | `opencloud-offsite-verify` |
| 4 | QNAP-Snapshots für beide LUNs (`opencloud-data`, `opencloud-config`) vorhanden | QNAP-Oberfläche |
| 5 | Schluss-Check aus I.2 grün | Ergebnisprotokoll I |
| 6 | Alle Geräte, Apps mit Dropbox-Sync und Freigaben umgestellt | Ergebnisprotokoll I |
| 7 | Mindestens ein Gast hat sich per Einladungsmail selbst angemeldet | Ergebnisprotokoll I |

**Danach — Rico, in dieser Reihenfolge:**
1. **Dropbox Backup beenden**, falls aktiv (*Dropbox-App → Einstellungen → Backups*), damit Schreibtisch/Dokumente wieder lokal auf dem Mac liegen (Stolperstein 26).
2. **Dropbox-App auf dem Mac abmelden und deinstallieren** (Menüleiste → Profil → *Einstellungen → Konto → Abmelden*, dann App in den Papierkorb). Den lokalen Ordner `~/Library/CloudStorage/Dropbox` (bzw. `~/Dropbox`) erst löschen, wenn klar ist, dass nichts darin fehlt — er ist nach Block G/I ohnehin vollständig in OpenCloud.
3. Dropbox-App auf iPhone/iPad löschen (Kamera-Upload ist seit I.1 aus).
4. In Dropbox unter *Einstellungen → Verbundene Apps* die App `pantheon-migration` entfernen; in der Developer-Konsole löschen.
5. In OpenCloud den App-Token `rclone-migration` löschen.
6. **QNAP → HBS 3 → Synchronisieren:** **alle** Aufträge mit Dropbox als Ziel deaktivieren (nicht löschen): den Auftrag für *PrivateCloud* und den Auftrag für den Bandordner, falls nicht schon in I.3a geschehen. Prüfen, dass kein anderer Auftrag einen deaktivierten nachträglich auslöst (Zeitplan „Ausführen nach Auftrag").
   > **⚠️ Stolperstein 44 — Zwei-Wege-Abgleich überträgt Löschungen.** Ein aktiver *Two-way Sync* spiegelt Löschungen in Dropbox auf die QNAP. Läuft er noch, wenn in Dropbox aufgeräumt, herabgestuft oder das Konto gelöscht wird, können die QNAP-Ordner mitgeleert werden. Deshalb Schritt 6 **vor** den Schritten 7 und 8.
7. **Dropbox-Abo kündigen** (Tarif auf Basic herabstufen). Das Konto bleibt mit dem Bestand lesbar, synchronisiert aber nicht mehr, sobald es über dem Basic-Kontingent liegt — als letzte Rückfallebene für einige Wochen.
8. **Konto löschen** ist unumkehrbar und ein eigener, späterer Schritt — frühestens nach dem nächsten Monats-Wartungsfenster mit grüner Restore-Probe. Im selben Schritt das QNAP-Volume *PrivateCloud* entfernen (gibt ≈ 1,34 TB frei) und den HBS-3-Auftrag löschen.

**Danach — Claude Code** (Startprompt „Führe J.1 aus"):

## J.1 — Migrationsreste entfernen

```bash
git rm -r apps/pantheon/opencloud/migration/
# kustomization.yaml: alle migration/*-Einträge entfernen (Stand 1.3: vier, inkl. seed-nfs.yaml)
kubectl kustomize apps/pantheon/opencloud/ > /dev/null && echo BUILD_OK
git add apps/pantheon/opencloud/kustomization.yaml
git commit -m "chore(opencloud): remove dropbox migration jobs after cutover"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl get cronjob,secret -n opencloud | grep -i migration || echo MIGRATION_REMOVED
```

> **Außerdem (seit 1.3):** NFS-Export `/PrivateCloud` in QTS entfernen (Rico); PV `opencloud-privatecloud-seed-nfs` hat `Retain` und verschwindet mit dem Prune, die Daten auf der QNAP bleiben unberührt. Zwei Müll-Dateien aus der Vorbefüllung (eine `.smbdelete*`, eine `~$*.docx`) in OpenCloud löschen — Pfade im Sitzungsprotokoll, nicht im Repository.
>
> `git rm` hat die Löschungen bereits vorgemerkt; `git add` nimmt nur die geänderte `kustomization.yaml` dazu. Das SOPS-verschlüsselte Secret bleibt in der Git-Historie. Weil Dropbox-App und App-Token widerrufen sind, ist es wertlos.

---

# Block K — Volltextsuche mit Tika *(Claude Code, ohne HALT; frühestens nach Block G)*

> **Warum erst jetzt?** Mit Tika extrahiert OpenCloud bei jeder neuen Datei den Text. Während der Migration hätte das 1,5–3 TB zusätzlich durch Tika geschickt — tagelange CPU-Last auf den Workern ohne Nutzen für die Kopie. Block K darf vor oder nach Block J laufen, aber nicht während einer Kopie (`kubectl get jobs -n opencloud` ohne laufenden `mig-*`-Job).

## K.1 — Eingangsprüfung

```bash
kubectl get jobs -n opencloud -o custom-columns=NAME:.metadata.name,ACTIVE:.status.active | grep -E 'mig-|offsite' || echo KEINE_JOBS
# Erwartung: kein Job mit ACTIVE=1 (der nächtliche Off-site-Lauf darf laufen, wenn sein Erstlauf abgeschlossen ist)
```

## K.2 — Tika und OpenCloud-Konfiguration

Claude Code übersetzt `search/tika.yml` nach `apps/pantheon/opencloud/tika.yaml`: Deployment + Service `tika` (Port 9998), Tag `__TIKA_TAG__`, `imagePullPolicy: IfNotPresent`, Renovate-Marker, `runAsNonRoot`, `drop: ALL`, requests 512Mi/250m, limits 2Gi, `readinessProbe` per HTTP auf `/tika`.

> **Umgesetzt 25.12.2026:** Tag `4.3.0` statt `4.2.0` aus Teil 0 — Upstream nutzt `latest`, und `latest` hatte am 25.12. denselben Digest wie `4.3.0` (gleiche Regel wie Teil 0). Benutzer 35002 aus dem Image (`USER 35002:35002`, tika-docker `minimal/Dockerfile`), zusätzlich `startupProbe` auf `/tika`. Renovate-Regel: `allowedVersions` `/^\d+\.\d+\.\d+$/` (keine `-1`-Builds, keine `-full`, keine SNAPSHOTs).

In D.4, Container `opencloud`, ergänzen (Abgleich gegen Upstream `search/tika.yml`):

```yaml
            - name: SEARCH_EXTRACTOR_TYPE
              value: tika
            - name: SEARCH_EXTRACTOR_TIKA_TIKA_URL
              value: http://tika:9998
            - name: FRONTEND_FULL_TEXT_SEARCH_ENABLED
              value: "true"
```

In `renovate.json` eine Regel für das Tika-Image ergänzen (nur reine Versionen wie `X.Y.Z` bzw. `X.Y.Z.W`, keine `-full`/`-slim`-Varianten wechseln — Variante aus Upstream beibehalten).

```bash
O=apps/pantheon/opencloud
kubectl kustomize "$O/" > /dev/null && echo BUILD_OK
python3 -m json.tool renovate.json > /dev/null && echo JSON_OK
git add "$O/tika.yaml" "$O/kustomization.yaml" "$O/opencloud/deployment.yaml" renovate.json
git commit -m "feat(opencloud): add apache tika for full-text search"
git show --stat HEAD                   # Rico zeigen, Freigabe abwarten
git pull --rebase && git push
flux reconcile kustomization flux-system --with-source
kubectl rollout status deploy/tika -n opencloud --timeout=5m
kubectl rollout status deploy/opencloud -n opencloud --timeout=30m
```

> Der OpenCloud-Neustart dauert nach der Migration länger (Stolperstein 7) — Block K abends starten, nicht während Gäste aktiv arbeiten.

## K.3 — Bestand nachindizieren

```bash
kubectl exec -n opencloud deploy/opencloud -c opencloud -- opencloud search --help
# Erwartung: ein Unterbefehl zum Indizieren aller Spaces (z. B. "index" mit --all-spaces)
```

Den ermittelten Befehl **einmal** per `kubectl exec` starten (Freigabe-Klick). Ermittelt mit 9.1.2 (25.12.2026):

```bash
kubectl exec -n opencloud deploy/opencloud -c opencloud -- sh -c 'nohup opencloud search index --all-spaces --force-rescan > /tmp/search-index.log 2>&1 &'
kubectl exec -n opencloud deploy/opencloud -c opencloud -- tail -5 /tmp/search-index.log   # je Space eine Zeile "[n/m SUCCESS] … indexed in …"
```

> **⚠️ Stolperstein 46 — Ohne `--force-rescan` keine Inhalte.** Seit der Migration steht jede Datei schon im Index (Name und Metadaten, Extraktor `basic`). `search index` überspringt bereits indizierte Dateien; erst `--force-rescan` schickt den Bestand durch Tika. `nohup … &` hält den Lauf unabhängig von der `kubectl`-Verbindung; ein Neustart von OpenCloud bricht ihn ab (dann neu starten). Er läuft im OpenCloud-Prozess weiter; Fortschritt über `kubectl top pod -n opencloud` (CPU von `tika`) und die Suchfunktion im Browser: ein Wort aus einem migrierten PDF suchen → Treffer.

### Ergebnisprotokoll Block K

| Prüfpunkt | Erwartung | Ist |
|---|---|---|
| Tika-Rollout | ok | ✅ 25.12.2026: `tika` und `opencloud` ausgerollt, Tika 4.3.0 aus dem OpenCloud-Pod erreichbar, Variablen gesetzt, `status.php` 9.1.2 |
| Nachindizierung gestartet | Befehl, Uhrzeit | ✅ 25.12.2026, 15:12 Uhr: `search index --all-spaces --force-rescan`; 2 Spaces, beide SUCCESS (`03_KLARTEO` 3 s, persönlicher Space 1 h 57 min), Tika ohne Neustart |
| Volltextsuche (Wort aus PDF) | Treffer | ✅ Treffer (Rico, 26.12.2026) |

---

# Teil L — Betrieb: Updates und Rückweg

## L.1 — Was ist wo gesichert?

| Datenart | Ort | Sicherung |
|---|---|---|
| Dateien, Metadaten, Freigaben, Versionen | PVC `opencloud-data` | QNAP-Snapshot (voll) + Off-site crypt (Dateien) |
| Interne Secrets und IDs | PVC `opencloud-config` | QNAP-Snapshot + Off-site crypt |
| OpenCloud-Konten (`idm/idm.boltdb`) | PVC `opencloud-data` | QNAP-Snapshot + Off-site crypt (mit dem Dateibaum) |
| Keycloak (Konten, Passwörter, OTP-Geräte, Clients, Sessions) | DB `keycloak` | Barman (WAL + täglich) |
| Manifeste, Realm-Anfangszustand, CSP | Git | Git |
| Grund-Secrets, SMTP-Passwort | SOPS | Git (verschlüsselt) |
| SMTP-Einstellungen von Keycloak (nach Import) | DB `keycloak` | Barman |
| crypt-Passwörter, Bootstrap-Admin | — | sicher verwahrt außerhalb von Pantheon und OpenCloud |

## L.2 — Update-Regeln

| Komponente | Patch | Minor/Major |
|---|---|---|
| OpenCloud | Release-Notes lesen → Merge → `rollout status --timeout=30m` → `status.php`-Version → Login im Browser | **Upgrade-Guide Pflicht** (Beispiel 7.0: neuer Service-Account für Sharing). Direkt vorher QNAP-Snapshot von Daten- und Config-LUN (Rico). Downtime einplanen (Stolperstein 7). |
| Keycloak | Merge, Login testen | On-Demand-Barman-Backup direkt vor dem Merge (DB-Migration ohne Rückweg) |
| Collabora | Merge, `.docx` öffnen | dto. |
| Tika | Merge, Suche nach einem Wort aus einem PDF | dto. |
| rclone | Merge; nächsten Off-site-Lauf prüfen | dto. |

**Grundsätze** (wie AFFiNE F.2): Tags gepinnt, `IfNotPresent`, Renovate-Regeln aus D.7. `init` und `opencloud` tragen **immer denselben Tag** — Renovate hebt beide Zeilen im selben Pull Request; beim manuellen Editieren beide ändern.

### L.2a — Linien- oder Minor-Wechsel mit Konfigurations-Patch

Die Upgrade-Guides verlangen bei Linienwechseln `opencloud init --diff` (Beispiel 7.2 → 9.1: neues Dienstkonto `auth_guest.service_account`; ohne Patch startet 9.1 nicht: `guestlinks: service_account_id must not be empty`). Der initContainer überspringt `init`, sobald `opencloud.yaml` existiert — der Patch kommt also **nicht** von selbst. Ablauf (Rico/Claude Code gemeinsam, Wartungsfenster):

1. QNAP-Snapshot von Daten- und Config-LUN (Rico).
2. Claude Code: Release-Notes und Upgrade-Guide lesen, Stolpersteine ins Rezept.
3. Patch erzeugen und prüfen: Wegwerf-Pod mit dem **neuen** Image, Config-PVC eingehängt, `opencloud init --diff` (Ausgabe prüfen — enthält Secrets, nur zusammengefasst berichten). Der Pod braucht das RWO-Volume: OpenCloud dafür per Commit auf `replicas: 0`.
4. Patch anwenden (`patch` im selben Pod), Tag-Bump committen, `replicas: 1`, Prüfungen D.8.

> Am 18.11.2026 nicht angewandt: die Instanz war leer, deshalb Neuinstallation (PVCs per Commit entfernt und neu angelegt).

## L.3 — Rückweg bei misslungenem OpenCloud-Upgrade

1. `kubectl scale deploy/opencloud -n opencloud --replicas=0`
2. QNAP: Snapshots von Daten- und Config-LUN von vor dem Upgrade zurückrollen.
3. Image-Tag per `git revert` zurück, reconcilen, hochskalieren.

> Ein reiner Image-Rollback ohne Snapshot reicht nicht, wenn das Upgrade Metadaten migriert hat (Beispiel 7.0: Space-Mitgliedschaften).

## L.4 — Regelmäßig

- Monatliches Wartungsfenster: Restore-Probe (`opencloud-offsite-verify`) mitlaufen lassen.
- App-Tokens mit abgelaufenem Zweck löschen (Stolperstein 14).
- Keycloak: Sessions und Konten der Gäste prüfen.
- Wird das Passwort von `noreply@rm-it.org` geändert: Stolperstein 24 (zwei Secrets + Keycloak-Admin-Konsole).

> **⚠️ Stolperstein 14 — App-Tokens überleben eine Sperre.** Wird ein Konto in Keycloak deaktiviert, bleiben seine App-Tokens in OpenCloud gültig. Darum immer mit Ablaufdatum anlegen und beim Entzug eines Zugangs zusätzlich in OpenCloud löschen.

> **⚠️ Stolperstein 19 — TUS-Abschluss bei großen Dateien.** Für OpenCloud 7.0 mit PosixFS wurde gemeldet, dass sehr große TUS-Uploads beim Abschluss hängen bleiben, während einfaches PUT funktioniert. Die Migration nutzt PUT; Clients nutzen TUS. Der Großdatei-Test in D.9/E.4 deckt das ab — nach Minor-Upgrades wiederholen.


## L.5 — Projekt-Space anlegen und teilen *(Rico, ~10 Min, seit 1.11)*

Für eine gemeinsame Ablage mit eigenem Kontingent, die nicht im persönlichen Bereich liegt (z. B. mit einem Geschäftspartner). Vorteil gegenüber einem freigegebenen Ordner: eigene Mitglieder und Rechte, eigener Papierkorb, eigenes Kontingent.

1. **Space anlegen:** `https://cloud.rm-it.org` → *Spaces* → **+ Neu** → Name → *Erstellen*.
2. **Kontingent:** App-Menü → *Administration* → *Spaces* → ⋯ am Space → **Kontingent ändern** → Wert → speichern. Kontrolle in derselben Liste: Gesamtgröße und Verwalter.
3. **Konto für Externe:** wie I.4, Schritt 1 (Keycloak, Rolle über `default-roles-opencloud` = *User Light*, Einladungsmail); die Person meldet sich einmal an (Stolperstein 27). Kontrolle: *Administration → Personen*, Rolle *User Light*.
4. **Mitglied aufnehmen:** Space öffnen → Mitglieder-Symbol bzw. ⓘ → *Mitglieder* → Person suchen → **Kann bearbeiten** (hochladen, umbenennen, löschen). *Kann verwalten* nur, wenn die Person selbst Mitglieder aufnehmen soll.
5. **Probe:** Die Person sieht den Space unter *Spaces* und lädt eine Testdatei hoch; Claude Code prüft die Datei unter `storage/users/projects/SPACE-ID/` auf dem Daten-PVC.

**Hinweise (geprüft am 22.12.2026 mit 9.1.2):**
- Gäste (*User Light*) dürfen Mitglied eines Spaces sein; eigenen Speicher bekommen sie dadurch nicht.
- Gelöschtes landet im Papierkorb **des Spaces** (`storage/users/projects/SPACE-ID/.Trash`), nicht bei Rico. Wer dort wiederherstellen darf, ist noch nicht geprüft.
- Das Off-site-Backup sichert Projekt-Spaces ohne weiteres Zutun mit; Papierkorb und laufende Uploads sind ausgeschlossen (H.3, seit 1.10).
- Kontingent und Belegung: *Administration → Spaces*. Vor dem Anlegen großer Spaces den freien Platz auf `opencloud-data` prüfen lassen.
---

## Definition of Done

**Sechs-Punkte-Checkliste (Pantheon-Standard):**

| # | Punkt | Umsetzung |
|---|---|---|
| 1 | Routing über Gateway API | Vier HTTPRoutes (keycloak, keycloak-admin, opencloud, collabora); Admin-Route nur am HTTPS-Listener; Timeouts `0s` für OpenCloud/Collabora |
| 2 | StorageClass `qnap-iscsi` | `opencloud-data`, `opencloud-config` |
| 3 | PostgreSQL-Connection | DB `keycloak` in `pantheon-pg`, Rolle + DB deklarativ |
| 4 | Frische SOPS-Secrets | `keycloak-db-role`, `opencloud-secret`, `opencloud-smtp`, `cloudflare-api-token`, `opencloud-migration` (temporär), `opencloud-offsite` |
| 5 | PodSecurity | Namespace `baseline` (Collabora-Capability, dokumentiert); alle übrigen Container `runAsNonRoot`, `drop: ALL`, `RuntimeDefault` |
| 6 | Renovate | Marker an allen Images; `packageRules` für OpenCloud, Keycloak, Collabora (D.7), Tika (K.2) |

**OpenCloud-spezifisch:**

| # | Punkt | Nachweis |
|---|---|---|
| 7 | HTTPS im LAN, gültiges Zertifikat | Block B |
| 8 | Login über Keycloak mit OTP, Registrierung aus, keine Demo-Konten, kein OpenCloud-Admin-Konto `admin` | C.4, C.5, D.9, E.1 |
| 9 | Keycloak-Admin nur im LAN, `master` nicht öffentlich | C.4, E.3 |
| 10 | Browser, Desktop, iOS von außen ohne Access-OTP | E.4 |
| 11 | Uploads > 100 MB über Cloudflare, Downloads > 1 GB im LAN | D.9, E.4 |
| 12 | Office im Browser, Volltextsuche | D.9, K.3 |
| 13 | Systemmails als `noreply@rm-it.org`: Keycloak (Einladung, Passwort vergessen), OpenCloud (Freigabe) | C.5, D.9, I.4 |
| 14 | Dropbox-Bestand vollständig, Hash-geprüft | G.4, I.2 |
| 15 | Backup dreischichtig, Restore-Probe grün | Block H |
| 16 | Dropbox-App deinstalliert, Abo gekündigt, Migrationsreste entfernt | Block J |

---

## Bewusst zurückgestellt

Reihenfolge = empfohlene Priorität, jeweils mit dem Risiko bis dahin.

0. **OpenCloud-Bezugsquelle ab April 2027 — Entscheidung bis 31.03.2027.** Laut Release-Notes 9.1.1 gibt es Production-Releases ab April 2027 nur mit Abonnement; Rolling (`opencloud-rolling`, alle ~3 Wochen, Major-Sprünge mit Upgrade-Anleitung) bleibt frei. Optionen: Abonnement, Wechsel auf Rolling (Renovate-Regel und Teil L anpassen, höherer Pflegeaufwand), Alternative. Offen und vorher zu klären: ob veröffentlichte Production-Tags abrufbar bleiben und wie lange 9.1 Fixes bekommt (in der Doku nicht beantwortet, Stand 18.11.2026). *Risiko:* ohne Entscheidung keine Sicherheits-Updates mehr für eine öffentlich erreichbare Dateiablage.

1. **Cloudflare-Rate-Limit auf den Keycloak-Login** (eine Regel im Free-Plan). *Risiko:* Brute-Force-Versuche erreichen Keycloak; dessen Sperre greift, erzeugt aber Last und Log-Rauschen.
2. **Monitoring.** Sensor „Alter von `offsite:last-success` > 36 h" und Pod-Neustarts im Namespace `opencloud` für das Monitoring-Rezept (CT 110–112). *Risiko:* ein still scheiternder Off-site-Lauf fällt erst bei der monatlichen Probe auf (Paperless-Erfahrung: 33 Tage).
3. **DMARC verschärfen** (`p=none` → `p=quarantine`), sobald alle Absender der Domain (AFFiNE, Keycloak, OpenCloud) eine Woche lang `dkim=pass` zeigen. *Risiko bis dahin:* gefälschte Mails mit Absender `@rm-it.org` werden von Empfängern nicht aussortiert.
4. **Virenprüfung (ClamAV).** *Risiko:* hochgeladene Dateien von Gästen werden nicht geprüft.
5. **`restricted`-Härtung** durch Umzug von Collabora in einen eigenen Namespace.
6. **SSO für AFFiNE und Paperless über Keycloak** — jetzt möglich, eigener Schritt je App.
7. **Kalender/Kontakte (Radicale)** — bewusst nicht Teil dieses Vorhabens. *Risiko:* keins für die Dropbox-Ablösung.
8. **Hochverfügbarkeit.** Eine Replica auf RWO-Volumes; Node-Ausfall = Unterbrechung bis zum Neustart.
9. **Euro-Office statt Collabora** — Alternative, gegenseitig ausschließend.
10. **Homepage-Kachel.**

---

## Rezept-Changelog

**1.15 (26.12.2026)** — **Block K ✅.** Tika 4.3.0 (statt 4.2.0, Upstream-`latest`), K.3 mit ermitteltem Befehl `search index --all-spaces --force-rescan` per `nohup`, **Stolperstein 46** (ohne `--force-rescan` keine Inhalte), Ergebnisprotokoll K.

**1.14 (25.12.2026)** — **Block I ✅.** Nachlauf der Bandordner 0/0, Freigabe an die Gruppe `band`, erster Gast vollständig. F.1: App-Token mit `--expiration 1440h` statt `720h`, **Stolperstein 45** (abgelaufener Token ergab `401` im Nachlauf); I.3 Schritt 6 verweist darauf.

**1.13 (23.12.2026)** — I.3a: Freigabe an die Gruppe `band` direkt nach dem Nachlauf, ohne auf alle Bandkonten zu warten; spätere Mitglieder nur über die Gruppe (neuer Schritt 6). Ergebnisprotokoll I: außer der Band keine Dropbox-Links.

**1.12 (23.12.2026)** — Ergebnisprotokoll I: Desktop und Telefon (ohne Foto-Übertragung) sowie Testreste (Schritt 7) eingetragen.

**1.11 (22.12.2026)** — **Neu L.5:** Projekt-Space anlegen, Kontingent setzen, Gast als Mitglied aufnehmen; geprüft mit dem ersten Projekt-Space (Gast als Mitglied möglich, Papierkorb im Space).

**1.10 (22.12.2026)** — Off-site-Backup: Papierkorb und laufende Uploads auch in Projekt-Spaces (`storage/users/projects/*`) ausgeschlossen; anlässlich des ersten Projekt-Spaces.

**1.9 (17.12.2026)** — Obsidian geklärt: aktive Vaults liegen in iCloud, keine Umstellung nötig (Teil 0 und Ergebnisprotokoll I ergänzt).

**1.8 (14.12.2026)** — SafeInCloud umgestellt.
- **F.1 Schritt 2:** `auth-app create --user-name` mit der Keycloak-ID statt `rico` (Stolperstein 38 ergänzt).
- **I.3 Schritt 5:** Ablauf für Apps mit Dropbox-Sync (Token je App mit einem Jahr Laufzeit, migrierten Ordner nutzen, erst ein Gerät, Token per Zwischenablage), Einzelheiten für SafeInCloud und den Umstieg auf „Safe“.
- **Ergebnisprotokoll I:** SafeInCloud ✅, Obsidian offen.

**1.7 (09.12.2026)** — Bandordner und HBS-Aufträge.
- **Neu I.3a:** Umzug des Bandordners von der QNAP-Cloud nach OpenCloud: Gastkonten und Gruppe zuerst, Stichtag mit QNAP-Freigabe auf *nur lesen*, letzter HBS-Abgleich, Auftrag deaktivieren, Nachlauf aus Dropbox, dann Freigabe beider Bandordner. I.3 Schritt 3 verweist darauf; Ergebnisprotokoll I um eine Zeile ergänzt.
- **Block J Schritt 6:** alle HBS-Aufträge mit Dropbox-Ziel deaktivieren, vor Herabstufung und Kontolöschung (Stolperstein 44).

**1.6 (08.12.2026)** — Block I, Schlusskopie und Schlussprüfung.
- **I.1 Schritt 4 neu:** Apps mit Dropbox als Sync-Ziel bis zur Umstellung in I.3 nur lesen.
- **Ergebnisprotokoll I:** Schlusskopie (215,554 KiB, 0 Fehler) und Schlussprüfung (95 348 gleich, 0 / 0) eingetragen.

**1.5 (03.12.2026)** — Block H abgeschlossen.
- **H.3 neu (Variante A):** Off-site-Backup als Sidecar `offsite` im OpenCloud-Pod statt CronJob mit `podAffinity` (Trident hängt das iSCSI-Volume nicht in einen zweiten Pod ein). Schleife mit Takt je Minute, täglicher Lauf 01:17 UTC, **An-/Aus-Schalter** in der ConfigMap, Renovate-Regel mit Freigabe für rclone. Skript beschrieben statt abgedruckt.
- **Korrekturen am Entwurf:** `--links` für die Links in `storage/metadata`; Ausschlüsse `nats`, `search`, `.Trash`, `.oc-tmp`; `--checkers 4` (10 Verbindungen je Sub-Account); Bandbreitenzeiten in UTC; Archiv nach Ordnerdatum statt `--min-age` (Stolperstein 42); crypt-Namen base64 und Modus `rename` in F.2 (Stolperstein 41, Stolperstein 35 angepasst); Restore-Probe mit busybox-kompatibler Größenangabe (Stolperstein 43).
- **H.4** per `kubectl exec` im Sidecar; **H.5** mit `--links`, gleicher Namenskodierung und Suchindex-Neuaufbau.
- Messwerte zum Erstlauf (Upload, `.mlock`-Dateien), Stolperstein 15 und Definition of Done Punkt 2 auf den Sidecar umgestellt.
- **Ergebnisprotokoll H** ausgefüllt, Blockplan: H ✅ 03.12.2026. Kontrolle `migration-rename` für Dropbox am 03.12. nachgeholt (`mig-rename-3`: 0 / 0).

**1.4 (30.11.2026)** — Block G abgeschlossen.
- **G.4b:** Abschluss nach dem Speichertest der QNAP (Wartungsfenster 29.11.2026, ein Riegel): Lesetest 0/0, `mig-repair-2` 4 abweichend (1 Änderung in Dropbox, 3 im November falsch geschrieben) und repariert, `mig-check-3` 0 Abweichungen. Neubewertung von `mig-repair-1`: überwiegend Lesefehler aus dem Cache der QNAP.
- **Stolperstein 40** als behoben markiert; Ergebnisprotokoll G ergänzt, Blockplan: G ✅ 30.11.2026. Hinweis für Block I zu Apps, die laufend in Dropbox schreiben.

**1.3 (25.11.2026)** — Blöcke F und G nach Durchführung (20.–24.11.2026).
- **F.1:** Dropbox-App braucht fünf Berechtigungen (Stolperstein 37); App-Token per `opencloud auth-app create` (Dienst `auth-app` in `OC_ADD_RUN_SERVICES`); WebDAV-Benutzer ist die **Keycloak-ID**, nicht `rico` (Stolperstein 38); Secret-Erzeugung als Skriptdatei statt Einfügeblock.
- **F.2:** Skript beschrieben statt abgedruckt (Modi `probe`, `test`, `seed`, `copy`, `check`, `repair`, `readtest`); `migration-check` ohne Daten-Volume (Trident `already mounted`).
- **F.0/F.3/F.4a/F.5:** Ergebnis Vergleich PrivateCloud, Vorbefüllung per NFS (nur lesend), `--timeout 1h` gegen Upload-Schleifen (Stolperstein 39), gelöschter Altordner (865 GB), QNAP-Müll-Ausschlüsse, `copy` statt `sync`, Desktop-Client pausieren, korrigierte Speicherschwelle mit `fstrim` vor Block H.
- **G.3/G.4a/G.4b:** Hash-Prüfung über WebDAV (Stolperstein 12 korrigiert), Reparaturmodus, Diagnose gekippter Bits mit Ursache QNAP-Speicher (Stolperstein 40); G offen bis nach dem Speichertest am 29.11.2026.
- **H/I/J:** Eingangsprüfung H (G.4 erledigt, `fstrim`), Hinweis virtuelle Dateien vor I, J.1 entfernt auch NFS-Export und Müll-Dateien.
- **Ergebnisprotokolle F und G** ausgefüllt, Blockplan: F ✅ 23.11.2026, G ⏸.


**1.2 (16.11.2026)** — Ergebnisse aus Teil 0, Entscheidungen Rico vom selben Tag.
- **Identität (Architekturentscheidung 3 neu):** Autoprovisioning ins eingebaute OpenCloud-Verzeichnis `idm` statt Keycloak + OpenLDAP. Grund: einziges Upstream-LDAP-Image `bitnamilegacy/openldap:2.6` seit 19.08.2025 ohne Updates. C.3.1 (OpenLDAP), LDAP-Passwort in A.2, LDAP-Prüfungen in C.4/C.6/E.1, LDAP-Export in H und `ldap-data` entfallen. Realm-Datei aus `opencloud-realm-autoprovisioning.dist.json` (Konten und Gruppen geleert, `opencloudGuest` als Default-Rolle). D.4 mit `PROXY_AUTOPROVISION_ACCOUNTS=true`, `sub` als Benutzerkennung, Rollen aus Claim `roles`, `OC_EXCLUDE_RUN_SERVICES=idp`. Neue Stolpersteine 27 (Konto erst nach erster Anmeldung) und 28 (Konten in zwei Systemen); Stolperstein 1 auf die Realm-Datei umgeschrieben; D.9 prüft die Benutzerliste (kein `admin`).
- **WOPI (Architekturentscheidung 5):** `collaboration` als Dienst im OpenCloud-Prozess unter `https://cloud.rm-it.org/wopi` (wie Upstream). Hostname `wopi.rm-it.org`, WOPI-Container, Service und Route entfallen; Collabora `aliasgroup1` auf `cloud.rm-it.org`.
- **0.6 Verlauf (17.11.2026):** Transfer lag in einem eigenen SSD-Pool (kein Gewinn für Pool 1); nach Abyss Of Hel (100 GB) und TimeMachine (1,5 TB) 4,4 TB frei → Eingang Block F erfüllt. UrdaSot-Archiv mit **rclone crypt vom Mac** statt HBS 3 (HBS-3-WebDAV verbindet nicht mit Hetzner, Zugangsdaten per `curl` bestätigt); Upload über 2,4-GHz-WLAN langsam und anfangs mit SMB-Timeouts → `--transfers 2 --checkers 4 --bwlimit 3.5M`.
- **0.6 abgeschlossen (19.11.2026):** Schritt 4 auf den tatsächlichen rclone-Ablauf umgeschrieben (Remotes, Kopie, `rclone check --download`, Remotes entfernen, Wiederherstellung ohne QNAP). Neue Stolpersteine 35 (crypt-Namen > 255 Byte → `403`, eine Datei mit gekürztem Namen) und 36 (stille SMB-Lesefehler im WLAN, eine Archivdatei neu hochgeladen). Erwartung frei ≈ 5,3 TB statt 5,5 TB; Ist 5,3 TB.
- **0.6 Nachtrag Time Machine (20.11.2026):** Sicherungsabbild nach dem Verkleinern nicht reparierbar (`fsck` Status 8) → gelöscht und neu angelegt. QTS bietet kein `_adisk._tcp` an (Bonjour-Liste ohne Time Machine), daher Ziel per `sudo tmutil setdestination -p "smb://Ripley@Nostromo.local/TimeMachineBackup"`. Erstsicherung brach im 2,4-GHz-WLAN (SMB `error 35`) und beim Zuklappen ab; über 5 GHz mit offenem Deckel am Netzteil vollständig.
- **Block E (20.11.2026):** Stolperstein 5 eingetreten (Envoy überschreibt `X-Forwarded-Proto` → OpenCloud-308-Schleife, Keycloak-Cookies ohne `Secure`) → `RequestHeaderModifier` an den Routen `keycloak` und `opencloud` (C.3.4, D.6 = Manifeste); „Always Use HTTPS" in der Cloudflare-Zone (E.2); E.3 prüft Cookies und HTTP→HTTPS. E.4: Desktop 4.0.0 synchronisiert unter macOS vollständig ohne Platzhalter → selektive Synchronisation direkt nach der Einrichtung; iOS-App beginnt abgebrochene Uploads neu.
- **F.3 (19.11.2026):** offene Entscheidung „Vorbefüllung aus PrivateCloud" mit Messung (Anzahl/Größe, mtime-Stichprobe, Abweichungsanteil) und Bewertungsregel; Zeile im Ergebnisprotokoll Block F.
- **Neu 0.6 (Rico):** Speicher im QNAP-Pool freiräumen (Transfer löschen, Abyss Of Hel und TimeMachine verkleinern, UrdaSot verschlüsselt auf die Storage Box archivieren und löschen). Teil 0 hatte 2,5 TB frei gegen 3,6 TB Bedarf gemessen. Block F prüft das als Eingang; das Archiv belegt voraussichtlich den Storage-Box-Sub-Account `u620152-sub2`, Block H nutzt deshalb `u620152-sub3`; Block J deaktiviert den HBS-3-Spiegel PrivateCloud und entfernt das Volume mit dem Konto-Löschen.
- **Block C (17.11.2026):** Stolperstein 29 (Upstream-Realm enthält echte Schlüssel → `KeyProvider` löschen, Prüfung `[0,0,0]`, Gegenprobe C.4/5), Stolperstein 30 (Dateiname = Realm-Name, `configMapGenerator` mit Schlüssel `openCloud-realm.json`), Stolperstein 31 (Route `keycloak-master-lan` nur am HTTPS-Listener für die Admin-Konsole), `loginTheme` geleert; C.5 mit Konto `rico-admin` und Hinweis zu grauem *Test connection*.
- **Block D (18.11.2026):** Neuinstallation auf **Production 9.1.1** (neue stable-Linie seit 17.11.2026, 7.2.0–7.2.5 im Update-Kanal kritisch; Architektur gegen den 9.1.1-Quelltext geprüft) per zwei Commits statt Upgrade mit Config-Patch; L.2a beschreibt den Patch-Weg für spätere Upgrades. Collabora: Rechte wie Helm-Chart-Default (kein `SYS_ADMIN`, `allowPrivilegeEscalation` nicht `false`), fester WOPI-Prüfschlüssel aus Secret `collabora-proof-key` (OpenCloud cached 12 h ohne Neuladen), `net.lok_allow.host`, `ssl.ssl_verification`. Pflicht-Abgleich: `IDM_CREATE_DEMO_USERS`, `FRONTEND_ARCHIVER_MAX_SIZE`, Liste gesperrter Link-Passwörter, `OC_DEFAULT_LANGUAGE=de`. D.4/D.5 im Rezept = tatsächliche Manifeste. Stolpersteine 32 (Admin-Passwort im Init-Log), 33 (Bind-Mount-Alarm akzeptiert), 34 (geerbte Rollen in Keycloak verborgen); Stolperstein 16 und „Bewusst zurückgestellt" Punkt 0 (Bezugsquelle ab April 2027). Renovate-Regeln für OpenCloud, Keycloak, Collabora.
- **Korrekturen:** OpenCloud-Tag 7.2.3 → 7.2.5; Laufzeitformel in 0.5 mit × 8000 statt × 8 (GB → Mbit).
- **A.2 in vier Schritte geteilt** (Eingaben einzeln, wie am 16.11.2026 ausgeführt): eine Passwortabfrage im selben Einfügeblock wie weitere Zeilen frisst sonst die Folgezeilen als Eingabe. Bootstrap-Admin-Passwort mit sprechendem Namen.

**1.1 (16.11.2026)** — Abgleich mit dem Cluster, Systemmails über IONOS, Fokus Dropbox-Ablösung.
- **Repo-Stand eingearbeitet** (Commit `1a72f8c`): Ablage unter `docs/rezepte/`, `CLAUDE.md` „Laufendes Vorhaben" wird in Teil 0.1 auf OpenCloud umgestellt; Regeln aus `CLAUDE.md` und `.claude/settings.json` übernommen (kein `sops`, kein `cloudflared` für Claude Code, Push nach Freigabe mit `git show --stat`, nur Dateien des Schritts stagen). Feste Werte statt Platzhalter: Listener `http`, Namespace `cert-manager`, Flux `infrastructure-networking`/`infrastructure-cert-manager`, Gateway-Manifest-Pfad, Tunnel-Catch-all.
- **Neu Architekturentscheidung 8:** Alle Systemmails über das IONOS-Postfach `noreply@rm-it.org` (wie AFFiNE ADR 5). Keycloak: `smtpServer` im Realm-Import mit `${SMTP_PASSWORD}`, „Passwort vergessen" an, Einladungslinks 72 h, Deutsch als Standardsprache. OpenCloud: Dienst `notifications` mit `NOTIFICATIONS_SMTP_*`. Secret `opencloud-smtp` in Block A. Neue Prüfungen in C.5 (*Test connection*, Einladungsmail an `rico`) und D.9 (Freigabe-Mail an `testgast` über die IONOS-Weiterleitung).
- **Gäste (I.4):** Einladung per Mail statt vorläufigem Passwort auf zwei Wegen; Gäste-Anleitung mit Selbstbedienungs-Reset.
- **Block A** nach Muster AFFiNE G.4 (Subshell, `kubectl create secret --dry-run=client`, Abbruch bei vorhandener Datei); F.1 ohne `<…>`-Platzhalter, Token aus `rclone authorize` direkt übernommen.
- **E.2** ist ein HALT für Rico (`cloudflared` gesperrt) → Block E hat zwei HALTs.
- **Block J** ergänzt um Dropbox-Backup beenden, Dropbox-App abmelden/deinstallieren, Abo kündigen, Konto später löschen; Teil 0 erfasst Apps mit Dropbox als Sync-Ziel.
- **Block K** nur noch Tika (mit Eingangsprüfung, Renovate-Regel, Nachindizierung); Radicale gestrichen (zurückgestellt, Punkt 7).
- Laufzeit-Hochrechnung für 1,5–3 TB aus Down-/Upload-Bandbreite (Teil 0.5).
- Proton- und Passwortmanager-Bezüge entfernt. Stolpersteine 23–26 neu (Tunnel am HTTP-Listener, Postfach-Passwort an drei Stellen, IONOS-Absender, Dropbox-Ordner auf dem Mac).
- Teil 0 neu nummeriert: 0.0 Ablage/Eingaben, 0.1 Repo, 0.2 Cluster, 0.3 Versionen, 0.4 Upstream, 0.5 abgeleitete Werte.

**1.0.2 (02.11.2026)** — Verweis auf das Proton-Rezept (in 1.1 wieder entfernt).

**1.0.1 (02.11.2026)** — Gäste.
- **Neu I.4:** Gastkonto anlegen (Rolle `opencloudGuest`, vorläufiges Passwort), Ordner teilen (optional über Gruppe), Zugangsdaten auf zwei Wegen übergeben, Anleitung für Gäste zum Weiterschicken (Browser, App, Desktop, optionaler zweiter Faktor), Passwort-Reset ohne SMTP, Gast entfernen. I.3 verweist darauf.

**1.0 (02.11.2026)** — Erstfassung. Ersetzt die Architekturnotiz vom Juni 2026.
- **Speicher (Architekturentscheidung 1):** PosixFS auf `qnap-iscsi` statt decomposedS3 auf MinIO-on-QNAP. MinIO-Community archiviert, PosixFS seit OpenCloud 2.0 Standard. Die Voraussetzung „MinIO zuerst" entfällt.
- **Zugang (Architekturentscheidung 2):** Kein Cloudflare Access, weil die Apps daran scheitern. Absicherung über Keycloak (OTP, Brute-Force, Registrierung aus), entfernte Demo-Konten, nicht öffentliche Admin-Konsole, eingeschränkte Realm-Pfade.
- **Identität (Architekturentscheidung 3):** Keycloak + OpenLDAP im Shared-User-Directory-Modus nach Upstream `idm/ldap-keycloak.yml`; Begründung jetzt funktional (einzige Hürde ohne Access) und zeitlich (IdP-Wahl vor der Migration).
- **Topologie (Architekturentscheidung 5):** WOPI als Container im OpenCloud-Pod; Wildcard-Zertifikat und HTTPS-Listener am Gateway als Voraussetzung (LAN-Direktweg, schließt zugleich die offene Gateway-TLS-Lücke).
- **Migration (Architekturentscheidung 6, Blöcke F, G, I, J):** rclone im Cluster von der Dropbox-API per WebDAV in OpenCloud; Prüfung per Dropbox-Hash gegen den lokalen PosixFS-Baum; Entscheidungstor vor der Kündigung.
- **Backup (Architekturentscheidung 7, Block H):** QNAP-Snapshots + nächtliches rclone crypt auf eigenen Storage-Box-Sub-Account mit 30-Tage-Archiv, LDAP-Export mit Betriebsattributen, Restore-Probe über Hash-Vergleich.
- **Agentische Struktur:** Blöcke mit Eingangsprüfung, ⏸ HALT-Kästen mit Fortsetzungssatz, STOPP-Bedingungen, Platzhalter-Prüfung vor jedem Commit, Ergebnisprotokoll je Block.
- Stolpersteine 1–22 vorab eingebettet.
- **Noch nicht live verifiziert** — Werte nach dem ersten Durchlauf abgleichen (→ 1.1).
