<div align="center">

# 🏛️ Pantheon

**Kubernetes-Homelab, betrieben wie Produktion: vollständig GitOps, nachvollziehbar dokumentiert, mit KI-Unterstützung unter menschlicher Kontrolle.**

[![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.35-326CE5?logo=kubernetes&logoColor=white)](https://kubernetes.io)
[![Talos Linux](https://img.shields.io/badge/Talos_Linux-v1.13-FF7300?logo=talos&logoColor=white)](https://www.talos.dev)
[![Sidero Omni](https://img.shields.io/badge/Sidero_Omni-managed-6E56CF)](https://www.siderolabs.com/platform/saas-for-kubernetes/)
[![Flux CD](https://img.shields.io/badge/Flux_CD-v2.8-5468FF?logo=flux&logoColor=white)](https://fluxcd.io)
[![Cilium](https://img.shields.io/badge/Cilium-v1.20-F8C517?logo=cilium&logoColor=black)](https://cilium.io)
[![CloudNativePG](https://img.shields.io/badge/CloudNativePG-PostgreSQL_18-4169E1?logo=postgresql&logoColor=white)](https://cloudnative-pg.io)
<br>
[![SOPS + age](https://img.shields.io/badge/Secrets-SOPS_%2B_age-2E7D32?logo=letsencrypt&logoColor=white)](https://github.com/getsops/sops)
[![Renovate](https://img.shields.io/badge/Renovate-self--hosted-1A1F6C?logo=renovate&logoColor=white)](https://docs.renovatebot.com)
[![Cloudflare](https://img.shields.io/badge/Cloudflare-Tunnel_%2B_Access-F38020?logo=cloudflare&logoColor=white)](https://www.cloudflare.com/zero-trust/)
[![Prometheus](https://img.shields.io/badge/Prometheus-Agent_%2B_Grafana-E6522C?logo=prometheus&logoColor=white)](https://prometheus.io)
[![Claude Code](https://img.shields.io/badge/Gebaut_mit-Claude_Code-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)

[Architektur](#-architektur) · [Stack](#-technologie-stack) · [Governance](#-governance) · [Human in the Loop](#-human-in-the-loop) · [KI](#-ki-im-repository) · [Roadmap](#-roadmap)

</div>

---

## Überblick

Dieses Repository ist die **einzige Quelle der Wahrheit** für den Cluster Pantheon: vom Betriebssystem der Nodes bis zur Anwendung deklarativ beschrieben, versioniert und von Flux CD laufend abgeglichen. Als DevOps-Portfolio zählt Nachvollziehbarkeit so viel wie die Infrastruktur: Jede Änderung ist ein Commit, jedes Vorhaben ein ausführbares Rezept mit Architekturentscheidungen und Changelog.

| | |
|---|---|
| 🖥️ **Nodes** | 7 × Talos Linux (3 Control Plane, 4 Worker), verwaltet über Sidero Omni |
| 🔁 **Änderungen** | 600+ Commits, ausschließlich über Git |
| 🤖 **Automatisierung** | ~180 Commits von Renovate, ~130 gemeinsam mit Claude Code |
| 📚 **Dokumentation** | 6 Rezepte unter [`docs/rezepte/`](docs/rezepte/) |
| 💾 **Backups** | lokal (Snapshots) und verschlüsselt off-site, mit Restore-Proben |

---

## 🏗 Architektur

```mermaid
flowchart TB
    user(["👤 Clients<br/>Browser · Desktop · Mobile"])

    subgraph cf["☁️ Cloudflare"]
        access["Access<br/>(Zero-Trust-Gate)"]
        tunnel["Tunnel"]
    end

    subgraph lan["🏠 Heimnetz"]
        subgraph pantheon["⎈ Pantheon: 7 Talos-Nodes (Omni)"]
            cloudflared["cloudflared"]
            gw["Cilium Gateway API<br/>HTTPS (Wildcard-Zertifikat)"]
            subgraph apps["Anwendungen"]
                paperless["Paperless-ngx"]
                opencloud["OpenCloud<br/>+ Keycloak + Collabora"]
                affine["AFFiNE"]
                homepage["Homepage"]
            end
            pg[("CloudNativePG<br/>pantheon-pg<br/>PostgreSQL 18, 2 Instanzen")]
            flux["Flux CD"]
            reno["Renovate"]
            agent["Prometheus-Agent<br/>+ kube-state-metrics"]
        end
        qnap[("QNAP<br/>iSCSI · NFS · Snapshots")]
        subgraph prox["Proxmox (LXC)"]
            mon["Prometheus · Alertmanager · Grafana"]
        end
    end

    gh[("GitHub<br/>k8s-cluster")]
    hetzner[("Hetzner<br/>Object Storage · Storage Box")]

    user --> access --> tunnel --> cloudflared --> gw
    user -.->|"im LAN direkt"| gw
    gw --> apps
    apps --> pg
    apps --> qnap
    pg --> qnap
    gh -- "Pull" --> flux
    reno -- "Pull Requests" --> gh
    agent -- "remote_write" --> mon
    pg -- "WAL + Base-Backups" --> hetzner
    apps -- "rclone crypt" --> hetzner
```

| Schicht | Umsetzung |
|---|---|
| **Betriebssystem** | Talos Linux: unveränderlich, ohne SSH, nur per API. Omni-Cluster-Template unter [`omni/`](omni/), per GitHub Actions validiert und synchronisiert. |
| **Netzwerk** | Cilium ersetzt kube-proxy, vergibt LoadBalancer-IPs per L2 und stellt die Gateway API. cert-manager holt ein Wildcard-Zertifikat per DNS-01. |
| **Plattform** | CloudNativePG als gemeinsamer PostgreSQL-Cluster, Barman-Cloud-Plugin, QNAP-CSI (Trident), metrics-server, Monitoring-Agent. |
| **Anwendungen** | je App eigener Namespace, eigene Flux-Kustomization, eigenes Rezept. |
| **Zugang** | Cloudflare Tunnel ohne offene Ports; Cloudflare Access vor ausgewählten Diensten; OpenCloud über Keycloak mit Zwei-Faktor (ohne Access, damit native Clients funktionieren). |

---

## 🧰 Technologie-Stack

| Bereich | Technologie | Stand (Dez. 2026) |
|---|---|---|
| Betriebssystem / Verwaltung | ![Talos](https://img.shields.io/badge/-Talos_Linux-FF7300?logo=talos&logoColor=white) ![Omni](https://img.shields.io/badge/-Sidero_Omni-6E56CF) | Talos v1.13.12, Template in Git |
| Kubernetes | ![Kubernetes](https://img.shields.io/badge/-Kubernetes-326CE5?logo=kubernetes&logoColor=white) | v1.35.4 |
| CNI / Ingress | ![Cilium](https://img.shields.io/badge/-Cilium-F8C517?logo=cilium&logoColor=black) | v1.20.1, Gateway API |
| GitOps | ![Flux](https://img.shields.io/badge/-Flux_CD-5468FF?logo=flux&logoColor=white) | v2.8.8 |
| Secrets / Zertifikate | ![SOPS](https://img.shields.io/badge/-SOPS_%2B_age-2E7D32) ![cert-manager](https://img.shields.io/badge/-cert--manager-0A5CBF?logo=letsencrypt&logoColor=white) | cert-manager v1.21.4 |
| Datenbanken / Backup | ![CloudNativePG](https://img.shields.io/badge/-CloudNativePG-4169E1?logo=postgresql&logoColor=white) ![Barman](https://img.shields.io/badge/-Barman_Cloud_Plugin-4169E1) | CNPG 1.30, PostgreSQL 18, Plugin v0.16.0 |
| Storage | ![QNAP](https://img.shields.io/badge/-QNAP_CSI-0063A6?logo=qnap&logoColor=white) | v1.6.2 |
| Zugang / Identität | ![Cloudflare](https://img.shields.io/badge/-Cloudflare-F38020?logo=cloudflare&logoColor=white) ![Keycloak](https://img.shields.io/badge/-Keycloak-4D4D4D?logo=keycloak&logoColor=white) | cloudflared 2026.12, Keycloak 26.8 |
| Monitoring | ![Prometheus](https://img.shields.io/badge/-Prometheus-E6522C?logo=prometheus&logoColor=white) ![Grafana](https://img.shields.io/badge/-Grafana-F46800?logo=grafana&logoColor=white) | Prometheus 3.17 |
| Automatisierung / CI | ![Renovate](https://img.shields.io/badge/-Renovate-1A1F6C?logo=renovate&logoColor=white) ![GitHub Actions](https://img.shields.io/badge/-GitHub_Actions-2088FF?logo=githubactions&logoColor=white) | Renovate 45.x im Cluster, self-hosted Runner |
| KI-Assistenz | ![Claude Code](https://img.shields.io/badge/-Claude_Code-D97757?logo=claude&logoColor=white) | Manifeste, Prüfungen, Commits, Rezepte |

> **Monitoring außerhalb des Clusters:** Ein Monitoring im überwachten Cluster fällt mit ihm aus. Im Cluster laufen daher nur Prometheus-Agent und kube-state-metrics; Auswertung und Alarmierung liegen in eigenen LXC-Containern ([`external/monitoring/`](external/monitoring/)).

### Anwendungen

| App | Zweck | Besonderheiten |
|---|---|---|
| ![Paperless-ngx](https://img.shields.io/badge/-Paperless--ngx-17541F?logo=paperlessngx&logoColor=white) | Dokumentenarchiv mit OCR | NFS-Eingang, Export und Off-site-Sync |
| ![OpenCloud](https://img.shields.io/badge/-OpenCloud-1C5D99) | Dateiablage ([Rezept](docs/rezepte/rezept-opencloud-pantheon.md)) | Keycloak mit Zwei-Faktor, Collabora, per Inhalts-Hash geprüfte Migration, Backup als rclone-Sidecar |
| ![AFFiNE](https://img.shields.io/badge/-AFFiNE-1E96EB) | Kollaboratives Whiteboard ([Rezept](docs/rezepte/rezept-affine-pantheon.md)) | pgvector, Systemmails mit SPF/DKIM/DMARC |
| ![Homepage](https://img.shields.io/badge/-Homepage-3B4252) | Startseite | Kubernetes-Widgets über metrics-server |
| ![paperless-test](https://img.shields.io/badge/-paperless--test-9E9E9E) | Testsystem | Rückbau geplant |

---

## 🏛 Governance

| Bereich | Regel | Durchsetzung |
|---|---|---|
| **Quelle der Wahrheit** | Nur GitOps: kein `kubectl apply/delete/edit/patch/replace`. `main` ist Produktion, ein Push ist ein Deployment. | Flux mit `prune: true` setzt Abweichungen zurück; Schreibbefehle für die KI technisch gesperrt |
| **Secrets** | Nur verschlüsselt in Git (SOPS/age, `data`/`stringData`). Erzeugen und Verschlüsseln ausschließlich durch den Maintainer. | [`.sops.yaml`](.sops.yaml); Prüfung, dass jede Wertzeile mit `ENC[` beginnt; `sops` und `kubectl get secret` für die KI gesperrt |
| **Freigabe** | Push nur nach ausdrücklicher Freigabe, vorher `git pull --rebase`, nie `--force` oder `reset --hard`. | Berechtigungsstufe „ask" bzw. „deny" in [`.claude/settings.json`](.claude/settings.json) |
| **Nachvollziehbarkeit** | Conventional Commits, ein Commit je Rezeptschritt, nur betroffene Dateien stagen; KI-Beteiligung per `Co-Authored-By`. | Commit-Historie |
| **Entscheidungen** | Architekturentscheidungen mit Alternativen in jedem Rezept; Abweichungen als Befund, Korrektur erst nach Bestätigung, dann Changelog. | Rezepte unter [`docs/rezepte/`](docs/rezepte/) |
| **Qualität** | Build-Check (`kubectl kustomize`) vor jedem Commit; Omni-Template wird bei Pull Requests per CI validiert. **Verify-then-document:** Erfolg wird am Ziel geprüft, nicht an Statusanzeigen. | [`.github/workflows/`](.github/workflows/), Ergebnisprotokolle *Ist vs. Erwartung* |
| **Abhängigkeiten** | Renovate-Pull-Requests nur nach Prüfung; Sonderregeln mit Begründung (siehe unten). | [`renovate.json`](renovate.json) |
| **Least Privilege** | Lesender ServiceAccount für Prüfungen, Renovate-Token ohne `workflow`-Berechtigung, CI-Runner nur im LAN, `kubectl` per OIDC über Omni. | RBAC, Token-Scopes |
| **Umfang** | Kein spekulatives Tooling; ein Vorhaben zur Zeit; Altbestand unter `legacy/` wird nicht reconciled. | [`CLAUDE.md`](CLAUDE.md) |

### Konventionen für Manifeste

Image-Tags konkret gepinnt (nie `latest`/`stable`), `imagePullPolicy: IfNotPresent` · eine Flux-Kustomization je App · Datenbanken deklarativ über CNPG-CRDs · PodSecurity `restricted`, sonst `baseline` mit Begründung · Routing nur über `HTTPRoute` am zentralen Gateway · keine `Job`-Objekte mit Renovate-erfassten Images (unveränderliches `spec.template` blockiert den Sync), Migrationen als initContainer.

### Leitplanken für Renovate

| Fall | Regel |
|---|---|
| PostgreSQL-Major | nur nach Freigabe; CNPG prüft das Image nicht gegen den Katalog und startete neue Binaries auf altem Datenverzeichnis. Major-Upgrades gehören ins Wartungsfenster. |
| Gevendorte Manifeste (Barman-Plugin, QNAP-Chart) | Tag-Bump ist Anlass zum Neu-Vendoren, kein Merge. |
| Gerenderte Omni-Manifeste | nur nach Freigabe; ein Merge löst einen unbeaufsichtigten Omni-Sync aus. |
| GitHub Actions | Token ohne `workflow`-Berechtigung, damit ein entwendeter Token nicht an den Omni-Schlüssel des Runners gelangt. |
| Backup-Sidecar | Merge nur außerhalb des Backup-Laufs. |
| Renovate selbst | erst ab 14 Tagen Alter. |
| metrics-server-Patches | Automerge; alles andere manuell. |

---

## 🤝 Human in the Loop

Die KI bereitet vor und prüft, der Mensch entscheidet. Die Kontrollpunkte sind an drei Stellen verankert: **organisatorisch** in [`CLAUDE.md`](CLAUDE.md), **technisch** in [`.claude/settings.json`](.claude/settings.json) und **ablaufbezogen** in den Rezepten.

```mermaid
flowchart TB
    r["📚 Rezeptschritt"] --> typ{"Markierung?"}
    typ -- "[Maintainer]<br/>⏸ HALT" --> m1["👤 Secret erzeugen,<br/>Weboberfläche, Gerät,<br/>unumkehrbare Entscheidung"]
    typ -- "[Claude Code]" --> c1["🤖 Manifest ändern<br/>+ Build-Check"]
    m1 --> c1
    c1 --> c2["🤖 Commit,<br/>Message + Diff-Statistik vorlegen"]
    c2 --> g1{"👤 Push freigeben?"}
    g1 -- "nein" --> c1
    g1 -- "ja" --> f["Flux spielt ein"]
    f --> v["🤖 Lesende Prüfung am Ziel<br/>Ist vs. Erwartung"]
    v --> g2{"Abweichung?"}
    g2 -- "nein" --> done["✅ Schritt im Blockplan abhaken"]
    g2 -- "ja" --> g3["👤 Befund + Vorschlag<br/>→ Entscheidung"]
    g3 --> cl["Korrektur ins Rezept (Changelog)"] --> r
```

| Kontrollpunkt | Mensch | KI |
|---|---|---|
| Secrets | erzeugt, verschlüsselt, ändert | erhält kopierfertige Befehlsblöcke zur Übergabe, prüft nur `ENC[` |
| Push / Deployment | gibt jeden Push frei | committet, legt Message und `git show --stat` vor |
| Weboberflächen (Omni, Cloudflare, App-Admin) | bedient sie | liefert genauen Klickpfad, prüft das Ergebnis |
| Abweichung vom Rezept | entscheidet | hält an, beschreibt Befund, macht Vorschlag |
| Renovate-Pull-Requests | merged | bewertet nur auf Anfrage |
| Wartungsskripte (Cluster, NAS, Hypervisor) | führt aus | bereitet Aufrufe vor, wertet Ausgaben aus |
| Anmeldung (`kubectl` per OIDC) | meldet sich an | umgeht nie, bittet um Anmeldung |

**Technische Berechtigungsstufen** (unabhängig vom Gesprächsverlauf durchgesetzt):

| Stufe | Beispiele |
|---|---|
| ✅ erlaubt | `git add/commit`, `kubectl get/describe/logs/kustomize`, `flux get/reconcile`, `kubectl cnpg status` |
| ❓ Rückfrage | `git push/merge`, `kubectl exec/run/scale`, `flux suspend/resume`, `omnictl`, `talosctl` |
| ⛔ verboten | `sops`, `kubectl get secret`, `kubectl apply/delete/edit/patch/replace`, `git push --force`, `git reset --hard`, `cloudflared`, Lesen von `~/.kube`, `~/.talos`, `~/.ssh` und SOPS-Schlüsseln |

---

## 🤖 KI im Repository

Ein großer Teil des Repositorys entsteht mit **[Claude Code](https://claude.com/claude-code)**, dem Kommandozeilen-Agenten von Anthropic, innerhalb der oben beschriebenen Leitplanken.

- **Recherche gegen die Quelle:** Annahmen in Rezepten werden gegen Upstream-Quellcode, Release-Notes und offizielle Dokumentation geprüft (z.B. [`apps/pantheon/opencloud/UPSTREAM.md`](apps/pantheon/opencloud/UPSTREAM.md)); ungeklärte Werte bleiben bis zur Prüfung als `__NAME__` markiert.
- **Manifeste und Commits** nach den Konventionen, mit Build-Check vor jedem Commit und `Co-Authored-By` in der Historie.
- **Prüfen und Berichten** als *Ist vs. Erwartung*, auch bei unbequemen Ergebnissen. Beispiele: ein gefährlicher PostgreSQL-Major-Bump wurde erkannt (heute eigene Renovate-Regel); gekippte Bits bei einer Datenmigration führten per Hash-Vergleich zu einem RAM-Defekt im NAS.
- **Rezepte:** Entwürfe, Blockpläne, Stolpersteine, Changelogs. Jeder Schritt ist für Mensch oder KI markiert, Befehle für den Menschen kommen kopierfertig ohne Platzhalter.

---

## 🧭 Arbeitsweise

Jedes Vorhaben folgt einem **Rezept** unter [`docs/rezepte/`](docs/rezepte/): Architekturentscheidungen mit Alternativen, Blockplan mit ⏸ HALT-Punkten, Erwartungswerte je Prüfschritt, Stolpersteine, „bewusst zurückgestellt" (mit dem bis dahin getragenen Risiko) und Changelog. Gearbeitet wird in **kurzen, abgeschlossenen Sitzungen**, ein Vorhaben zur Zeit; jede Sitzung endet mit Stand und ✅ im Blockplan. Plattform-Updates (Talos, Kubernetes, Storage, Hypervisor) laufen in einem **regelmäßigen Wartungsfenster** mit Pre- und Post-Checks.

```mermaid
sequenceDiagram
    autonumber
    participant C as Claude Code
    participant M as Maintainer
    participant G as GitHub (main)
    participant F as Flux CD
    participant K as Pantheon
    C->>C: Manifest ändern, Build-Check, Commit
    C->>M: Commit vorlegen
    M->>G: Push freigeben
    G-->>F: neue Revision
    F->>K: reconcile (SOPS im Cluster entschlüsselt)
    C->>K: lesend prüfen
    C->>M: Ist vs. Erwartung
```

---

## 💾 Backup und Wiederherstellung

```mermaid
flowchart LR
    pg[("pantheon-pg")] -- "WAL kontinuierlich<br/>+ Base-Backup täglich" --> s3[("Hetzner<br/>Object Storage")]
    pl["Paperless"] -- "Export" --> nfs["QNAP NFS"] -- "Sync" --> box[("Hetzner Storage Box<br/>rclone crypt")]
    oc["OpenCloud"] --> snap["QNAP-Snapshots"]
    oc -- "Sidecar, nächtlich" --> box
```

Ein Backup gilt erst nach geprobtem Restore als Backup; für `pantheon-pg` und OpenCloud sind Restore-Tests dokumentiert.

**Wiederaufbau:** Nodes über Omni aus [`omni/cluster-template-pantheon.yaml`](omni/cluster-template-pantheon.yaml) → Flux auf `clusters/pantheon` bootstrappen → age-Schlüssel als Secret `sops-age` einspielen → Flux stellt den Zustand aus Git her → Daten aus Barman, Snapshot oder Off-site-Kopie zurückspielen.

---

## 🗺 Roadmap

```mermaid
flowchart LR
    a["✅ Plattform<br/>Talos · Omni · Cilium · Flux<br/>CNPG · Barman · Monitoring"] --> b["✅ Paperless · Homepage<br/>AFFiNE"]
    b --> c["🔄 OpenCloud<br/>Umstieg · Altsystem abschalten<br/>Volltextsuche"]
    c --> d["📝 Docmost"] --> e["📝 OpenProject"] --> f["📝 Rückbau<br/>paperless-test"]
```

| Status | Vorhaben | Inhalt |
|---|---|---|
| 🔄 läuft | [OpenCloud](docs/rezepte/rezept-opencloud-pantheon.md) | Blöcke 0–H abgeschlossen (geprüfte Migration, Off-site-Backup mit Restore-Probe). Offen: **I** Umstieg, **J** Entscheidungstor und Abschaltung des bisherigen Cloud-Speichers, **K** Volltextsuche mit Apache Tika. |
| 📝 geplant | [Docmost](docs/rezepte/rezept-docmost-pantheon.md) | Wiki als Nachfolger von AFFiNE; Inhalte ziehen um, danach Abbau von AFFiNE hinter einem Entscheidungstor. |
| 📝 geplant | [OpenProject](docs/rezepte/rezept-openproject-pantheon.md) | Projekt- und Aufgabenplanung nach demselben Muster (Datenbank in `pantheon-pg`, Snapshots, Off-site-Sidecar, Access). |
| 📝 geplant | [Rückbau paperless-test](docs/rezepte/rezept-paperless-test-rueckbau.md) | Testsystem samt LUNs, Datenbank und Rolle entfernen; das Produktivsystem bleibt nachweislich unberührt. |
| 💡 später | Monitoring als Code | Monitoring-Container per Terraform statt manuellem Rollout. |

| Zeitraum | Meilenstein |
|---|---|
| Mai 2025 | erster Cluster mit Flux CD (heute `legacy/`) |
| Mai 2026 | Neuaufbau als **Pantheon** mit Talos und Omni |
| Juni–Juli 2026 | CloudNativePG, Renovate, cert-manager, Barman-Backup, Homepage, Paperless-ngx, Cloudflare Tunnel |
| Nov.–Dez. 2026 | AFFiNE, externes Monitoring, OpenCloud mit Keycloak, Collabora und Off-site-Backup |

---

## 📁 Repository-Struktur

```
k8s-cluster/
├── clusters/pantheon/         # Flux-Bootstrap, eine Flux-Kustomization je Komponente
├── apps/pantheon/<app>/       # Workloads
├── infrastructure/controllers/
│   ├── databases/             # CNPG-Operator, pantheon-pg, Rollen, Datenbanken, Backups
│   ├── barman-plugin/         # gevendortes Release-Manifest
│   ├── cert-manager/          # HelmRelease
│   ├── networking/            # LB-Pool, L2, Gateway, Zertifikate, cloudflared
│   ├── storage/qnap-iscsi/    # gevendortes Trident-Chart
│   ├── monitoring/            # Prometheus-Agent, kube-state-metrics
│   ├── metrics-server/        # gerendert über hack/render-metrics-server.sh
│   ├── renovate/              # Renovate als CronJob
│   └── access/                # lesender Zugang für Prüfungen
├── omni/                      # Omni-Cluster-Template, Patches, gerenderte Manifeste
├── external/monitoring/       # Konfiguration des externen Monitorings
├── docs/rezepte/              # ausführbare Rezepte
├── hack/                      # Hilfsskripte
├── .github/workflows/         # Omni-Template validieren und synchronisieren
├── .claude/settings.json      # Berechtigungen für Claude Code
├── CLAUDE.md                  # Arbeitsanweisungen für Claude Code
├── renovate.json              # Renovate-Regeln mit Begründungen
├── .sops.yaml                 # Verschlüsselungsregeln
└── legacy/, */legacy/         # Altbestand, nicht reconciled
```

---

<div align="center">

**Rico Müller** · [github.com/RicoMueller](https://github.com/RicoMueller)

Bereitgestellt als Referenz, ohne Gewähr. <sub>Stand: Dezember 2026</sub>

</div>
