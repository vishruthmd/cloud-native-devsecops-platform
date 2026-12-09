{{/*
Expand the name of the chart.
*/}}
{{- define "task-board.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
If the release name already contains the chart name it is used as-is;
otherwise the chart name is appended. Names are limited to 63 characters.
*/}}
{{- define "task-board.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "task-board.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels.
*/}}
{{- define "task-board.labels" -}}
helm.sh/chart: {{ include "task-board.chart" . }}
{{ include "task-board.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels.
*/}}
{{- define "task-board.selectorLabels" -}}
app.kubernetes.io/name: {{ include "task-board.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Component labels. Accepts a dict with "root" (the chart context) and
"component" (the component name).
Usage:
  {{- include "task-board.componentLabels" (dict "root" . "component" "backend") | nindent 4 }}
*/}}
{{- define "task-board.componentLabels" -}}
{{ include "task-board.labels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Fully qualified names for each component. The base name is truncated so the
component suffix always fits within the 63-character limit.
*/}}
{{- define "task-board.backend.fullname" -}}
{{- printf "%s-backend" (include "task-board.fullname" . | trunc 52) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "task-board.frontend.fullname" -}}
{{- printf "%s-frontend" (include "task-board.fullname" . | trunc 52) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "task-board.postgresql.fullname" -}}
{{- printf "%s-postgresql" (include "task-board.fullname" . | trunc 52) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "task-board.migration.fullname" -}}
{{- printf "%s-migration" (include "task-board.fullname" . | trunc 52) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Shared ConfigMap and Secret names.
*/}}
{{- define "task-board.configMapName" -}}
{{- printf "%s-config" (include "task-board.fullname" . | trunc 56) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "task-board.secretName" -}}
{{- printf "%s-secret" (include "task-board.fullname" . | trunc 56) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Resolve an image reference from a dict with "repository" and "tag".
Usage:
  {{ include "task-board.image" (dict "repository" .Values.backend.image.repository "tag" .Values.backend.image.tag) }}
*/}}
{{- define "task-board.image" -}}
{{- printf "%s:%s" .repository .tag }}
{{- end }}
