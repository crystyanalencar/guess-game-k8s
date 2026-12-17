#!/usr/bin/env bash
# Gera os manifestos puros (plano B, sem Helm no cluster) a partir do chart.
# Uso (da raiz do repositório): scripts/render-manifests.sh
# Aplicação: kubectl apply -f k8s/manifests/
set -euo pipefail

# Os caminhos abaixo são relativos à raiz, de onde quer que o script seja chamado.
cd "$(dirname "${BASH_SOURCE[0]}")/.."

readonly CHART=k8s/guess-game
readonly OUT=k8s/manifests
readonly NS=guess-game
readonly CABECALHO="# GERADO por scripts/render-manifests.sh — não editar à mão"

mkdir -p "${OUT}"

# O Namespace vem antes dos demais recursos (o kubectl apply -f dir/ segue a ordem alfabética).
cat > "${OUT}/00-namespace.yaml" <<YAML
${CABECALHO}
apiVersion: v1
kind: Namespace
metadata:
  name: ${NS}
  labels:
    app.kubernetes.io/name: guess-game
    app.kubernetes.io/part-of: guess-game
YAML

{
  echo "${CABECALHO}"
  helm template guess-game "${CHART}" --namespace "${NS}"
} > "${OUT}/guess-game.yaml"

echo "Manifestos gerados em ${OUT}/"
