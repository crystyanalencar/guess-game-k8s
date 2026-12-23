{{/* Nome curto do chart (nameOverride tem precedência). */}}
{{- define "guess-game.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 40 | trimSuffix "-" }}
{{- end }}

{{/*
Prefixo dos recursos. Limitado a 40 caracteres para sobrar espaço aos sufixos
(-postgres-headless etc.) dentro do limite de 63 caracteres de nomes DNS.
Com a release "guess-game" resulta em "guess-game".
*/}}
{{- define "guess-game.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 40 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 40 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 40 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/* Nomes por componente (usados por Deployments, Services, HPA, PDB e NetworkPolicies). */}}
{{- define "guess-game.backend.fullname" -}}
{{- printf "%s-backend" (include "guess-game.fullname" .) }}
{{- end }}

{{- define "guess-game.frontend.fullname" -}}
{{- printf "%s-frontend" (include "guess-game.fullname" .) }}
{{- end }}

{{- define "guess-game.postgres.fullname" -}}
{{- printf "%s-postgres" (include "guess-game.fullname" .) }}
{{- end }}

{{- define "guess-game.postgres.headlessName" -}}
{{- printf "%s-postgres-headless" (include "guess-game.fullname" .) }}
{{- end }}

{{- define "guess-game.postgres.secretName" -}}
{{- printf "%s-postgres-auth" (include "guess-game.fullname" .) }}
{{- end }}

{{- define "guess-game.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Labels de seleção: imutáveis em Deployment/StatefulSet, por isso só name, instance e component.
Uso: include "guess-game.selectorLabels" (dict "ctx" . "component" "backend")
*/}}
{{- define "guess-game.selectorLabels" -}}
app.kubernetes.io/name: {{ include "guess-game.name" .ctx }}
app.kubernetes.io/instance: {{ .ctx.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Labels do pod template: só as que não mudam entre versões do chart. helm.sh/chart e
app.kubernetes.io/version no template fariam todo bump do chart recriar todos os pods.
*/}}
{{- define "guess-game.podLabels" -}}
{{ include "guess-game.selectorLabels" . }}
app.kubernetes.io/part-of: {{ .ctx.Chart.Name }}
{{- end }}

{{/* Labels recomendadas completas (metadados dos recursos, fora do pod template). */}}
{{- define "guess-game.labels" -}}
helm.sh/chart: {{ include "guess-game.chart" .ctx }}
{{ include "guess-game.selectorLabels" . }}
app.kubernetes.io/part-of: {{ .ctx.Chart.Name }}
app.kubernetes.io/version: {{ .ctx.Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .ctx.Release.Service }}
{{- end }}

{{/* repositório:tag; a tag é obrigatória para nunca cair em latest por omissão. */}}
{{- define "guess-game.image" -}}
{{- printf "%s:%s" .repository (required "a tag da imagem é obrigatória (nunca use latest)" .tag) }}
{{- end }}
