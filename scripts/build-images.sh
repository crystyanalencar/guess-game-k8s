#!/usr/bin/env bash
# Constrói e publica as imagens do backend e do frontend no Docker Hub, para amd64 e arm64.
# Só quem mantém as imagens precisa disto: o deploy usa as imagens já publicadas.
#
# Uso (da raiz do repositório, depois de "docker login"):
#   scripts/build-images.sh <usuario-docker-hub> <tag>
#   ex.: scripts/build-images.sh crystyan 1.0.0
#
# Pré-requisitos: submódulo app/ baixado (git submodule update --init) e, em máquina de uma só
# arquitetura, emulação da outra registrada (docker run --privileged --rm tonistiigi/binfmt --install all).
set -euo pipefail

usuario="${1:?informe o usuario do Docker Hub}"
tag="${2:?informe a tag, ex. 1.0.0}"
plataformas="linux/amd64,linux/arm64"

[ -f app/run.py ] || { echo "app/ vazio: rode git submodule update --init" >&2; exit 1; }

for componente in backend frontend; do
  docker buildx build \
    --platform "$plataformas" \
    -f "docker/$componente/Dockerfile" \
    -t "$usuario/guess-$componente:$tag" \
    --push \
    .
done

for componente in backend frontend; do
  docker buildx imagetools inspect "$usuario/guess-$componente:$tag" | grep -E 'Name:|Platform:'
done
