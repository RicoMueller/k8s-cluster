#!/usr/bin/env bash
# Rendert omni/manifests/cilium.yaml aus dem offiziellen Helm-Chart
# (Pantheon-Konvention: helm template, kein helm install).
#
# Aufruf:  bash hack/render-cilium.sh   danach:  git diff omni/manifests/cilium.yaml
#
# ACHTUNG: Ein Push von omni/** auf main loest omni-sync aus und aendert den
# Cluster. Eine neue CHART_VERSION daher nur im Wartungsfenster rendern und
# committen. Nie einzelne Image-Tags im Manifest anheben: Der Job
# hubble-generate-certs-<hash> ist unveraenderlich, ein Tag-Bump ohne neuen
# Hash blockiert den gesamten Omni-Manifest-Sync (siehe d37989e).
#
# Bewusst ohne Renovate-Marker: Der Custom Manager fuer hack/render-*.sh wuerde
# sonst Pull Requests ohne neu gerendertes Manifest oeffnen.
set -euo pipefail

CHART_VERSION="1.20.1"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${REPO_ROOT}/omni/manifests/cilium.yaml"

command -v helm >/dev/null 2>&1 || { echo "helm nicht gefunden" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# Eigene, leere Helm-Konfiguration: unabhaengig von lokal eingerichteten
# Repositories und deren Cache.
export HELM_REPOSITORY_CONFIG="${TMP}/repositories.yaml"
export HELM_REPOSITORY_CACHE="${TMP}/cache"

FLAGS=(
  --set ipam.mode=kubernetes
  --set kubeProxyReplacement=true
  # Talos: Capabilities ohne SYS_MODULE, cgroup v2 ist bereits eingehaengt,
  # API-Server ueber KubePrism (localhost:7445).
  --set 'securityContext.capabilities.ciliumAgent={CHOWN,KILL,NET_ADMIN,NET_RAW,IPC_LOCK,SYS_ADMIN,SYS_RESOURCE,DAC_OVERRIDE,FOWNER,SETGID,SETUID}'
  --set 'securityContext.capabilities.cleanCiliumState={NET_ADMIN,SYS_ADMIN,SYS_RESOURCE}'
  --set cgroup.autoMount.enabled=false
  --set cgroup.hostRoot=/sys/fs/cgroup
  --set k8sServiceHost=localhost
  --set k8sServicePort=7445
  --set gatewayAPI.enabled=true
  # Ohne Cluster-Zugriff kennt helm template die GatewayClass-API nicht und
  # liesse die GatewayClass sonst weg.
  --set gatewayAPI.gatewayClass.create=true
  --set l2announcements.enabled=true
  --set k8sClientRateLimit.qps=50
  --set k8sClientRateLimit.burst=100
  --set loadBalancer.algorithmAnnotation=true
  # cronJob statt helm: Zertifikate entstehen im Cluster, kein Secret im Git.
  --set hubble.tls.auto.method=cronJob
  --set rollOutCiliumPods=true
)

helm template cilium cilium \
  --repo https://helm.cilium.io/ \
  --version "${CHART_VERSION}" \
  --namespace kube-system \
  "${FLAGS[@]}" > "${TMP}/cilium.yaml"

if grep -q '^kind: Secret$' "${TMP}/cilium.yaml"; then
  echo "Abbruch: Render enthaelt kind: Secret, ${OUT#"${REPO_ROOT}/"} bleibt unveraendert" >&2
  exit 1
fi

cat "${TMP}/cilium.yaml" > "${OUT}"
echo "gerendert: ${OUT#"${REPO_ROOT}/"} (Chart ${CHART_VERSION})"
