<div align="center">

# 🏛️ Pantheon

**Ein Kubernetes-Cluster für den Alltag, der wie in der Produktion betrieben wird: vollständig über GitOps, dokumentiert und gemeinsam mit KI gebaut.**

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

[Architektur](#-architektur) · [Plattform](#-technologie-stack) · [Arbeitsweise](#-arbeitsweise-rezepte-abende-blöcke) · [Regeln](#-regeln-und-restriktionen) · [KI im Repository](#-ki-im-repository) · [Roadmap](#-roadmap)

</div>

---

## Worum es geht

Pantheon ist mein Homelab-Cluster, und dieses Repository ist seine **einzige Quelle der Wahrheit**. Alles vom Betriebssystem der Nodes bis zur letzten Anwendung ist deklarativ beschrieben, versioniert und wird von Flux CD laufend mit dem Cluster abgeglichen. Darauf laufen Dienste, die ich und mein Geschäftspartner tatsächlich nutzen: Dokumentenarchiv, Dateiablage als Ersatz für Dropbox, Whiteboard, Startseite.

Pantheon ist zugleich ein **DevOps-Portfolio**. Nachvollziehbarkeit zählt deshalb so viel wie die Infrastruktur selbst: Jede Änderung ist ein Commit, jedes Vorhaben hat ein ausführbares Rezept mit Architekturentscheidungen und Changelog, und jede Abweichung vom Plan wird festgehalten.

| | |
|---|---|
| 🖥️ **Nodes** | 7 × Talos Linux (3 Control Plane, 4 Worker), verwaltet über Sidero Omni |
| 🔁 **Änderungen** | 600+ Commits, alle über Git; kein `kubectl apply` im Alltag |
| 🤖 **Automatisierung** | ~180 Commits von Renovate, ~130 Commits gemeinsam mit Claude Code |
| 📚 **Dokumentation** | 6 Rezepte unter [`docs/rezepte/`](docs/rezepte/) mit Architekturentscheidungen, Stolpersteinen und Changelog |
| 💾 **Backups** | Datenbank, Dokumente und Dateien jeweils lokal (Snapshots) **und** verschlüsselt off-site bei Hetzner, mit Restore-Proben |

---

## 🏗 Architektur

```mermaid
flowchart TB
    user(["👤 Nutzer<br/>Browser · Desktop · Apps"])

    subgraph cf["☁️ Cloudflare"]
        access["Access<br/>(Zero-Trust-Gate)"]
        tunnel["Tunnel"]
    end

    subgraph lan["🏠 Heimnetz"]
        subgraph pantheon["⎈ Pantheon: 7 Talos-Nodes (Omni)"]
            cloudflared["cloudflared"]
            gw["Cilium Gateway API<br/>pantheon-gateway<br/>HTTPS *.rm-it.org"]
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

**Schichten, von unten nach oben:**

1. **Betriebssystem:** Talos Linux, unveränderlich, ohne SSH, nur per API. Die Maschinenkonfiguration liegt als Omni-Cluster-Template unter [`omni/`](omni/) und wird per GitHub Actions auf einem selbst gehosteten Runner validiert und synchronisiert.
2. **Netzwerk:** Cilium als CNI ersetzt kube-proxy, vergibt LoadBalancer-IPs per L2-Announcement und stellt die Gateway API bereit. cert-manager holt ein Wildcard-Zertifikat von Let's Encrypt per DNS-01.
3. **Plattform:** CloudNativePG mit einem gemeinsamen PostgreSQL-Cluster für alle Apps, Barman-Cloud-Plugin für das Off-site-Backup, QNAP-CSI (Trident) für iSCSI-Volumes, metrics-server, Monitoring-Agent.
4. **Anwendungen:** je App ein eigener Namespace, eine eigene Flux-Kustomization und ein eigenes Rezept.
5. **Zugang:** Cloudflare Tunnel ohne offene Ports am Router, davor bei ausgewählten Diensten Cloudflare Access. Für OpenCloud gibt es bewusst kein Access-Gate, damit die nativen Apps funktionieren; dort schützt Keycloak mit Zwei-Faktor-Anmeldung.

---

## 🧰 Technologie-Stack

| Bereich | Technologie | Stand (Dez. 2026) | Rolle |
|---|---|---|---|
| Betriebssystem | ![Talos](https://img.shields.io/badge/-Talos_Linux-FF7300?logo=talos&logoColor=white) | v1.13.12 | unveränderliches Kubernetes-OS |
| Maschinenverwaltung | ![Omni](https://img.shields.io/badge/-Sidero_Omni-6E56CF) | Cluster-Template in Git | Nodes, Upgrades, OIDC-Zugang für `kubectl` |
| Kubernetes | ![Kubernetes](https://img.shields.io/badge/-Kubernetes-326CE5?logo=kubernetes&logoColor=white) | v1.35.4 | |
| CNI und Ingress | ![Cilium](https://img.shields.io/badge/-Cilium-F8C517?logo=cilium&logoColor=black) | v1.20.1 | kube-proxy-Ersatz, L2/LB-IPs, Gateway API |
| GitOps | ![Flux](https://img.shields.io/badge/-Flux_CD-5468FF?logo=flux&logoColor=white) | v2.8.8 | eine Kustomization je Komponente |
| Secrets | ![SOPS](https://img.shields.io/badge/-SOPS_%2B_age-2E7D32) | | nur `data`/`stringData` verschlüsselt |
| Zertifikate | ![cert-manager](https://img.shields.io/badge/-cert--manager-0A5CBF?logo=letsencrypt&logoColor=white) | v1.21.4 | Wildcard-Zertifikat per DNS-01 |
| Datenbanken | ![CloudNativePG](https://img.shields.io/badge/-CloudNativePG-4169E1?logo=postgresql&logoColor=white) | CNPG 1.30, PostgreSQL 18 | Rollen und Datenbanken als CRDs |
| Datenbank-Backup | ![Barman](https://img.shields.io/badge/-Barman_Cloud_Plugin-4169E1) | v0.16.0 | WAL-Archiv + tägliches Base-Backup nach Hetzner |
| Storage | ![QNAP](https://img.shields.io/badge/-QNAP_CSI-0063A6?logo=qnap&logoColor=white) | v1.6.2 | iSCSI-Volumes, NFS, Snapshots |
| Externer Zugang | ![Cloudflare](https://img.shields.io/badge/-Cloudflare-F38020?logo=cloudflare&logoColor=white) | cloudflared 2026.12 | Tunnel + Access, keine offenen Ports |
| Identität | ![Keycloak](https://img.shields.io/badge/-Keycloak-4D4D4D?logo=keycloak&logoColor=white) | 26.8 | OIDC mit Zwei-Faktor für OpenCloud |
| Monitoring | ![Prometheus](https://img.shields.io/badge/-Prometheus-E6522C?logo=prometheus&logoColor=white) ![Grafana](https://img.shields.io/badge/-Grafana-F46800?logo=grafana&logoColor=white) | Prometheus 3.17 | Agent im Cluster, Auswertung außerhalb (siehe unten) |
| Abhängigkeiten | ![Renovate](https://img.shields.io/badge/-Renovate-1A1F6C?logo=renovate&logoColor=white) | 45.x, im Cluster | Pull Requests für Images, Charts, Skripte |
| CI | ![GitHub Actions](https://img.shields.io/badge/-GitHub_Actions-2088FF?logo=githubactions&logoColor=white) | self-hosted Runner | Omni-Template validieren und synchronisieren |
| KI-Assistenz | ![Claude Code](https://img.shields.io/badge/-Claude_Code-D97757?logo=claude&logoColor=white) | | Manifeste, Prüfungen, Commits, Rezepte |

> **Warum das Monitoring außerhalb liegt:** Ein Monitoring, das im überwachten Cluster läuft, fällt mit ihm aus. Im Cluster sammeln deshalb nur ein Prometheus-Agent und kube-state-metrics; sie schreiben per `remote_write` an Prometheus, Alertmanager und Grafana in eigenen LXC-Containern auf Proxmox. Deren Konfiguration liegt unter [`external/monitoring/`](external/monitoring/).

---

## 📦 Was auf Pantheon läuft

### Anwendungen

| App | Zweck | Besonderheiten | Rezept |
|---|---|---|---|
| ![Paperless-ngx](https://img.shields.io/badge/-Paperless--ngx-17541F?logo=paperlessngx&logoColor=white) | Dokumentenarchiv mit OCR | Scan-Eingang per NFS, nächtlicher Export und Off-site-Sync | — |
| ![OpenCloud](https://img.shields.io/badge/-OpenCloud-1C5D99) | Dateiablage, löst Dropbox ab | Keycloak mit Zwei-Faktor, Collabora für Office im Browser, Migration aus Dropbox per Inhalts-Hash geprüft, Off-site-Backup als rclone-Sidecar | [rezept-opencloud](docs/rezepte/rezept-opencloud-pantheon.md) |
| ![AFFiNE](https://img.shields.io/badge/-AFFiNE-1E96EB) | Kollaboratives Whiteboard | Live-Bearbeitung zu zweit, pgvector, Systemmails mit SPF/DKIM/DMARC | [rezept-affine](docs/rezepte/rezept-affine-pantheon.md) |
| ![Homepage](https://img.shields.io/badge/-Homepage-3B4252) | Startseite für alle Dienste | Kubernetes-Widgets über metrics-server | — |
| ![paperless-test](https://img.shields.io/badge/-paperless--test-9E9E9E) | Testsystem | Rückbau geplant | [rezept-paperless-test-rueckbau](docs/rezepte/rezept-paperless-test-rueckbau.md) |

### Plattform (Flux-Kustomizations in [`clusters/pantheon/`](clusters/pantheon/))

```mermaid
flowchart LR
    fs["flux-system"] --> cm["infrastructure-cert-manager"]
    cm --> bp["infrastructure-barman-plugin"]
    cm --> cert["infrastructure-certificates"]
    fs --> db["infrastructure-databases<br/>(CNPG-Operator)"]
    db --> dbc["infrastructure-databases-cluster<br/>(pantheon-pg)"]
    fs --> net["infrastructure-networking<br/>(LB-Pool, L2, Gateway, cloudflared)"]
    fs --> sto["infrastructure-storage<br/>(QNAP-CSI)"]
    fs --> ctl["infrastructure-controllers<br/>(metrics-server)"]
    fs --> mon["infrastructure-monitoring"]
    fs --> ren["infrastructure-renovate"]
    fs --> acc["access-wartung-reader<br/>(lesender Zugang)"]
    fs --> apps["apps-paperless · apps-opencloud<br/>apps-affine · apps-homepage<br/>apps-paperless-test"]
```

---

## 🔁 GitOps-Ablauf

```mermaid
sequenceDiagram
    autonumber
    participant C as Claude Code
    participant R as Rico
    participant G as GitHub (main)
    participant F as Flux CD
    participant K as Pantheon

    C->>C: Manifest ändern, kubectl kustomize (BUILD_OK)
    C->>C: Commit (Conventional Commits)
    C->>R: Commit-Message und git show --stat zeigen
    R->>G: Push freigeben
    G-->>F: neue Revision
    F->>K: reconcile (SOPS-Entschlüsselung im Cluster)
    C->>K: lesend prüfen: get / describe / logs
    C->>R: Ergebnis als Ist vs. Erwartung
```

Ein Push auf `main` ist ein Deployment. Deshalb gibt es kein „schnell mal im Cluster ändern": Wer etwas ändert, ändert es in Git, und Flux macht den Cluster wieder gleich, falls doch jemand am Cluster vorbei arbeitet.

---

## 🧭 Arbeitsweise: Rezepte, Abende, Blöcke

Jedes Vorhaben beginnt mit einem **Rezept** unter [`docs/rezepte/`](docs/rezepte/). Ein Rezept ist keine nachträgliche Dokumentation, sondern die Arbeitsgrundlage, die Schritt für Schritt ausgeführt wird:

- **Architekturentscheidungen** mit Alternativen und Begründung (z.B. Barman-Cloud-Plugin statt In-Tree-Backup, PosixFS statt MinIO, Keycloak statt Cloudflare-Access-OTP für OpenCloud).
- **Blockplan** mit Aufwand je Beteiligtem, Wirkung im Cluster und markierten **⏸ HALT**-Punkten, an denen ein Mensch eingreifen muss (Secrets, Weboberflächen, unumkehrbare Entscheidungen).
- **Erwartungswerte** für jeden Prüfschritt; nach jedem Block werden die echten Ausgaben eingetragen.
- **Stolpersteine** und ein **Changelog**: Weicht die Realität vom Rezept ab, wird angehalten, der Befund beschrieben und die bestätigte Korrektur ins Rezept übernommen.
- **„Bewusst zurückgestellt"**: Komfort- und Härtungsthemen, jeweils mit dem Risiko, das man bis dahin trägt.

Gearbeitet wird in **kurzen, sequenziellen Sitzungen** (etwa 30 Minuten, ein „Abend" je Sitzung, ein Vorhaben zur Zeit). Am Ende jeder Sitzung steht ein Stand (erledigt, offen, Befunde) und ein ✅ mit Datum im Blockplan.

Dazu kommt ein **monatliches Wartungsfenster** am letzten Sonntag für Talos-, Kubernetes- und Storage-Updates sowie Pflege von QNAP und Proxmox, vorbereitet mit Skripten, Pre- und Post-Checks und Protokoll.

---

## 📏 Regeln und Restriktionen

### Harte Regeln

| # | Regel | Warum |
|---|---|---|
| 1 | **Nur GitOps.** Kein `kubectl apply/delete/edit/patch/replace`. | Der Cluster soll jederzeit aus Git reproduzierbar sein. |
| 2 | **Secrets nie im Klartext.** Alle Secrets sind mit SOPS/age verschlüsselt; nur der Mensch erzeugt und verschlüsselt sie. | Kein Geheimnis landet in einem Chat, einem Log oder einem Commit. |
| 3 | **Push nur mit Freigabe**, vorher `git pull --rebase`, nie `--force`. | Ein Push auf `main` ist ein Deployment. |
| 4 | **Renovate-Pull-Requests nur nach Prüfung mergen.** | Manche Updates sind keine Updates, sondern Anlässe für einen eigenen Ablauf (siehe unten). |
| 5 | **Verify-then-document.** Erfolg wird am Ziel geprüft, nicht aus grünen Statusanzeigen abgeleitet. | „Ready" heißt nicht „funktioniert". |
| 6 | **Rezept folgen, nicht improvisieren.** | Abweichungen sind Befunde, keine Gelegenheiten. |
| 7 | **Kein spekulatives Tooling.** | Nur, was der aktuelle Schritt braucht. |

### Konventionen für Manifeste

- **Image-Tags immer konkret gepinnt** (nie `latest`, `stable`, `beta`), `imagePullPolicy: IfNotPresent`.
- **Pro App eine Flux-Kustomization** mit `prune: true` und SOPS-Entschlüsselung; keine gemeinsame Sammel-Kustomization.
- **Datenbanken deklarativ** über CNPG-CRDs (`DatabaseRole`, `Database`) im gemeinsamen Cluster `pantheon-pg`.
- **PodSecurity `restricted`**, wo das Image es zulässt; sonst `baseline` mit begründendem Kommentar.
- **Routing ausschließlich über `HTTPRoute`** an das zentrale `pantheon-gateway`.
- **Keine `Job`-Objekte mit Renovate-erfassten Images** in Flux-Pfaden (unveränderliches `spec.template` blockiert sonst den Sync); Migrationen laufen als initContainer.
- **Vor jedem Commit** ein Build-Check mit `kubectl kustomize`.
- **Conventional Commits** (`feat(opencloud): …`), ein Commit je abgeschlossenem Rezeptschritt.

### Leitplanken für Renovate

Renovate läuft als CronJob im Cluster und öffnet Pull Requests gegen dieses Repository. Die Regeln in [`renovate.json`](renovate.json) halten fest, wo ein einfacher Tag-Bump gefährlich wäre; jede Regel trägt ihre Begründung als `description`:

| Fall | Regel |
|---|---|
| **PostgreSQL-Major** | nur nach Freigabe: CNPG prüft das Image nicht gegen den Katalog und würde neue Binaries auf altem Datenverzeichnis starten. Ein Major ist ein Vorhaben fürs Wartungsfenster. |
| **Gevendorte Manifeste** (Barman-Plugin, QNAP-Chart) | ein Tag-Bump ist der Anlass zum Neu-Vendoren, kein Update zum Mergen. |
| **Gerenderte Omni-Manifeste** | nur nach Freigabe: ein Merge löst einen unbeaufsichtigten Omni-Sync aus. |
| **GitHub Actions** | der Renovate-Token hat bewusst keine `workflow`-Berechtigung, damit ein entwendeter Token nicht an den Omni-Schlüssel des Runners gelangt. |
| **OpenCloud-Backup-Sidecar** | Merge nur abends nach dem nächtlichen Lauf, sonst bricht ein laufendes Backup ab. |
| **Renovate selbst** | erst ab 14 Tagen Alter (Zwei-Wochen-Regel). |
| **metrics-server-Patches** | werden automatisch gemergt; alles andere bleibt manuell. |

---

## 🤖 KI im Repository

Ein großer Teil dieses Repositorys entsteht im Zusammenspiel mit **[Claude Code](https://claude.com/claude-code)**, dem Kommandozeilen-Agenten von Anthropic. Die KI arbeitet dabei nicht frei, sondern in einem klar abgesteckten Rahmen. Der Grundgedanke: **Die KI schreibt und prüft, der Mensch entscheidet und hält die Schlüssel.**

### Rollenverteilung

| 👤 Rico | 🤖 Claude Code |
|---|---|
| Secrets erzeugen, verschlüsseln, ändern | Manifeste anlegen und ändern |
| `git push` freigeben (= Deployment) | Build-Checks, Commits |
| Weboberflächen: Omni, Cloudflare, Admin-Oberflächen der Apps | lesende Prüfungen im Cluster (`kubectl get/describe/logs`, `flux get`) |
| Entscheidungen bei Abweichungen vom Rezept | Abweichungen erkennen, beschreiben, Vorschlag machen |
| Wartungsskripte ausführen | Aufrufe vorbereiten, Ausgaben auswerten, nachprüfen |

### Drei Ebenen von Leitplanken

```mermaid
flowchart LR
    A["📜 CLAUDE.md<br/>Regeln, Konventionen,<br/>Repository-Karte,<br/>laufendes Vorhaben"] --> B["🔐 .claude/settings.json<br/>technisch erzwungen:<br/>allow · ask · deny"]
    B --> C["📚 Rezepte<br/>Schritte mit [Rico]/[Claude Code],<br/>⏸ HALT-Punkte,<br/>Erwartungswerte"]
```

1. **[`CLAUDE.md`](CLAUDE.md)** ist die Arbeitsanweisung, die Claude Code zu Beginn jeder Sitzung liest: harte Regeln, Manifest-Konventionen, Commit-Stil, eine Karte des Repositorys (welche Pfade gevendort sind, was nicht angefasst wird) und das gerade laufende Vorhaben.
2. **[`.claude/settings.json`](.claude/settings.json)** setzt die wichtigsten Regeln technisch durch, unabhängig davon, was im Gespräch passiert:

   | Stufe | Beispiele |
   |---|---|
   | ✅ **erlaubt** | `git add/commit`, `kubectl get/describe/logs/kustomize`, `flux get/reconcile`, `kubectl cnpg status` |
   | ❓ **nur mit Rückfrage** | `git push`, `git merge`, `kubectl exec/run/scale`, `flux suspend/resume`, `omnictl`, `talosctl` |
   | ⛔ **verboten** | `sops`, `kubectl get secret`, `kubectl apply/delete/edit/patch/replace`, `git push --force`, `git reset --hard`, `cloudflared`, Lesen von `~/.kube`, `~/.talos`, `~/.ssh`, SOPS-Schlüsseln |

3. **Rezepte** sind so geschrieben, dass Claude Code sie ausführen kann: Jeder Schritt ist mit **[Rico]** oder **[Claude Code]** markiert, Befehle für den Menschen kommen als kopierfertige Blöcke ohne Platzhalter, und an jedem ⏸ HALT wartet die KI.

### Wie KI konkret hilft

- **Recherche gegen die Quelle statt aus dem Gedächtnis.** Annahmen in Rezepten werden gegen Upstream-Quellcode, Release-Notes und offizielle Doku geprüft (z.B. AFFiNE-Setup-Code am Tag `v0.27.4`, OpenCloud-Compose-Dateien in [`apps/pantheon/opencloud/UPSTREAM.md`](apps/pantheon/opencloud/UPSTREAM.md)). Unklare Werte stehen bis zur Prüfung als `__NAME__` im Rezept.
- **Manifeste und Commits** nach den Konventionen, mit Build-Check vor jedem Commit. Commits, an denen Claude mitgewirkt hat, tragen eine `Co-Authored-By`-Zeile und sind so in der Historie nachvollziehbar.
- **Prüfen und Berichten** als *Ist vs. Erwartung*, auch wenn das Ergebnis unbequem ist. Beispiele aus den Rezepten: Ein PostgreSQL-Major-Bump von Renovate wurde als gefährlich erkannt (heute eigene Renovate-Regel), gekippte Bits bei der Dropbox-Migration führten über Hash-Vergleiche zu einem defekten RAM-Riegel im NAS.
- **Rezepte schreiben und pflegen:** Entwürfe, Changelogs, Stolpersteine.

### Was die KI nicht tut

Sie sieht keine Secrets im Klartext, verändert den Cluster nicht direkt, pusht nicht ohne Freigabe, merged keine Renovate-Pull-Requests auf eigene Faust und führt keine Skripte aus, die Cluster, NAS oder Hypervisor verändern. Bei einem Anmeldefehler von `kubectl` (OIDC über Omni) bittet sie um die Anmeldung, statt sie zu umgehen.

---

## 💾 Backup und Desaster-Recovery

```mermaid
flowchart LR
    subgraph daten["Daten"]
        pg[("pantheon-pg")]
        pl["Paperless<br/>Dokumente"]
        oc["OpenCloud<br/>Dateien"]
    end
    subgraph lokal["lokal (QNAP)"]
        snap["Volume-Snapshots"]
        nfs["NFS-Export"]
    end
    subgraph offsite["off-site (Hetzner)"]
        s3[("Object Storage<br/>WAL + Base-Backups")]
        box[("Storage Box<br/>rclone crypt")]
    end
    pg -- "kontinuierlich + täglich" --> s3
    pl -- "02:30 Export" --> nfs -- "03:00 Sync" --> box
    oc --> snap
    oc -- "nächtlich, Sidecar" --> box
```

Ein Backup gilt erst als Backup, wenn der **Restore geprobt** ist. Für `pantheon-pg` und OpenCloud gibt es dokumentierte Restore-Tests in den Rezepten.

**Wiederaufbau des Clusters:**

1. Talos-Nodes über Omni aus [`omni/cluster-template-pantheon.yaml`](omni/cluster-template-pantheon.yaml) bereitstellen.
2. Flux auf `clusters/pantheon` bootstrappen.
3. Den age-Schlüssel als Secret `sops-age` einspielen, damit Flux entschlüsseln kann.
4. Flux stellt den gesamten Zustand aus Git wieder her.
5. Datenbank aus Barman, Dateien aus Snapshot oder Off-site-Kopie zurückspielen.

---

## 🔒 Sicherheit

- **Unveränderliches OS:** Talos ohne SSH und Shell, Verwaltung nur per API.
- **Keine offenen Ports:** externer Zugang nur über Cloudflare Tunnel; Cloudflare Access als Zero-Trust-Gate vor ausgewählten Diensten, Keycloak mit Zwei-Faktor für OpenCloud.
- **Secrets verschlüsselt in Git:** SOPS/age, nur `data`/`stringData`; der Schlüssel existiert im Cluster und beim Menschen, nicht bei der KI.
- **Least Privilege:** eigener lesender ServiceAccount für Wartungsprüfungen, Renovate-Token ohne `workflow`-Berechtigung, CI-Runner nur im LAN.
- **TLS überall:** Wildcard-Zertifikat von Let's Encrypt auch für den direkten Weg im LAN.
- **E-Mail-Authentifizierung:** Systemmails der Apps mit SPF, DKIM und DMARC.

---

## 🗺 Roadmap

```mermaid
flowchart LR
    done1["✅ Plattform<br/>Talos · Omni · Cilium · Flux<br/>CNPG · Barman · Monitoring"] --> done2["✅ Paperless · Homepage<br/>✅ AFFiNE"]
    done2 --> now["🔄 OpenCloud<br/>Block I: Umstieg<br/>J: Dropbox kündigen<br/>K: Volltextsuche"]
    now --> n1["📝 Docmost<br/>Wiki, löst AFFiNE ab"]
    n1 --> n2["📝 OpenProject<br/>Projektplanung"]
    n2 --> n3["📝 Rückbau<br/>paperless-test"]
```

| Status | Vorhaben | Inhalt |
|---|---|---|
| 🔄 **läuft** | [OpenCloud](docs/rezepte/rezept-opencloud-pantheon.md) | Blöcke 0 bis H abgeschlossen (Migration geprüft, Off-site-Backup mit Restore-Probe). Als Nächstes **Block I**: Dropbox einfrieren, Schlusskopie, Geräte umstellen. Danach **Block J**: Entscheidungstor nach mindestens 30 Tagen Alltag, dann Dropbox kündigen. **Block K**: Volltextsuche mit Apache Tika. |
| 📝 geplant | [Docmost](docs/rezepte/rezept-docmost-pantheon.md) | Gemeinsames Wiki; Dokumente und Whiteboards ziehen aus AFFiNE um, danach Abbau von AFFiNE hinter einem Entscheidungstor. |
| 📝 geplant | [OpenProject](docs/rezepte/rezept-openproject-pantheon.md) | Projekt- und Aufgabenplanung für die Firma, gleiches Muster: Datenbank in `pantheon-pg`, PVC mit Snapshots, Off-site-Sidecar, Access vor dem Login. |
| 📝 geplant | [Rückbau paperless-test](docs/rezepte/rezept-paperless-test-rueckbau.md) | Testsystem vollständig entfernen, inklusive LUNs, Datenbank und Rolle; jeder Block prüft, dass das Produktivsystem unberührt bleibt. |
| 💡 später | Monitoring als Code | Die Monitoring-Container auf Proxmox werden heute von Hand ausgerollt; Ziel ist ein eigenes Terraform-/Proxmox-Projekt. |
| 🔁 laufend | Wartungsfenster | monatlich: Talos- und Kubernetes-Updates, Pflege von QNAP und Proxmox, Prüfung der Renovate-Pull-Requests mit Sonderregeln. |

### Bisheriger Weg

| Zeitraum | Meilenstein |
|---|---|
| Mai 2025 | erster Cluster mit Flux CD (heute unter `legacy/`) |
| Mai 2026 | Neuaufbau als **Pantheon**: Talos + Omni, Cluster-Template in Git |
| Juni 2026 | CloudNativePG, Renovate im Cluster, Homepage, metrics-server, cert-manager, Barman-Off-site-Backup |
| Juli 2026 | Paperless-ngx mit deklarativer Datenbank, Cloudflare Tunnel |
| Nov. 2026 | AFFiNE, externes Monitoring, OpenCloud mit Keycloak und Collabora |
| Dez. 2026 | Dropbox-Migration geprüft, OpenCloud-Off-site-Backup, Rezepte für Docmost und OpenProject |

---

## 📁 Repository-Struktur

```
k8s-cluster/
├── clusters/pantheon/         # Flux-Bootstrap + eine Flux-Kustomization je Komponente
├── apps/pantheon/<app>/       # Workloads: paperless, opencloud, affine, homepage, paperless-test
├── infrastructure/controllers/
│   ├── databases/             # CNPG-Operator, Cluster pantheon-pg, Rollen, Datenbanken, Backups
│   ├── barman-plugin/         # gevendortes Release-Manifest
│   ├── cert-manager/          # HelmRelease
│   ├── networking/            # LB-Pool, L2-Policy, Gateway, Zertifikate, cloudflared
│   ├── storage/qnap-iscsi/    # gevendortes Trident-Chart
│   ├── monitoring/            # Prometheus-Agent, kube-state-metrics
│   ├── metrics-server/        # gerendert über hack/render-metrics-server.sh
│   ├── renovate/              # Renovate als CronJob
│   └── access/                # lesender Zugang für Wartungsprüfungen
├── omni/                      # Omni-Cluster-Template, Patches, gerenderte Manifeste (Cilium, Gateway-API-CRDs)
├── external/monitoring/       # Konfiguration von Prometheus, Alertmanager, Grafana außerhalb des Clusters
├── docs/rezepte/              # ausführbare Rezepte je Vorhaben
├── hack/                      # Hilfsskripte (Render, Prüfungen)
├── .github/workflows/         # Omni-Template validieren und synchronisieren
├── .claude/settings.json      # Berechtigungen für Claude Code
├── CLAUDE.md                  # Arbeitsanweisungen für Claude Code
├── renovate.json              # Renovate-Regeln mit Begründungen
├── .sops.yaml                 # Verschlüsselungsregeln
└── legacy/, */legacy/         # Altbestand vor Pantheon, wird nicht reconciled
```

---

<div align="center">

**Rico Müller** · [github.com/RicoMueller](https://github.com/RicoMueller)

Diese Konfiguration dient als Referenz und wird ohne Gewähr bereitgestellt.

<sub>Stand: Dezember 2026</sub>

</div>
