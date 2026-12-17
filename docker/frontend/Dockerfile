# syntax=docker/dockerfile:1

# Frontend: build do React (estágio 1) servido pelo NGINX, que também repassa /api ao backend (estágio 2).
# Contexto do build: a raiz do repositório (o código vem do submódulo app/).
#   docker buildx build -f docker/frontend/Dockerfile .

ARG NODE_VERSION=18.17.0-alpine
ARG NGINX_VERSION=1.28.3-alpine

# ---- Estágio 1: build do React ----
# BUILDPLATFORM: o build do React roda na arquitetura da máquina que constrói. O resultado é
# HTML/JS, igual para amd64 e arm64; emular o npm na outra arquitetura multiplica o tempo.
FROM --platform=$BUILDPLATFORM node:${NODE_VERSION} AS build
WORKDIR /app

# O Cypress (devDependency) baixa um binário de centenas de MB no install; o build não usa.
ENV CYPRESS_INSTALL_BINARY=0

COPY app/frontend/package.json app/frontend/package-lock.json ./
RUN npm ci

COPY app/frontend/ ./

# O Create React App grava REACT_APP_* no JavaScript durante o build.
# /api = mesma origem do NGINX, que repassa para o Service do backend.
ARG REACT_APP_BACKEND_URL=/api
RUN npm run build

# ---- Estágio 2: NGINX servindo o build ----
FROM nginx:${NGINX_VERSION}
COPY --from=build /app/build /usr/share/nginx/html
COPY docker/frontend/default.conf.template /etc/nginx/templates/default.conf.template
# Valor padrão; no Kubernetes o chart define BACKEND_URL apontando para o Service do backend.
ENV BACKEND_URL=http://backend:5000
EXPOSE 80
