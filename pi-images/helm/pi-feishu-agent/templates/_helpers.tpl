{{- define "pi-feishu.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "pi-feishu.fullname" -}}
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

{{- define "pi-feishu.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "pi-feishu.labels" -}}
helm.sh/chart: {{ include "pi-feishu.chart" . }}
{{ include "pi-feishu.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "pi-feishu.selectorLabels" -}}
app.kubernetes.io/name: {{ include "pi-feishu.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "pi-feishu.secretName" -}}
{{- if .Values.existingSecret }}
{{- .Values.existingSecret }}
{{- else }}
{{- printf "%s-config" (include "pi-feishu.fullname" .) }}
{{- end }}
{{- end }}

{{- define "pi-feishu.dataClaim" -}}
{{- if .Values.persistence.existingClaim }}
{{- .Values.persistence.existingClaim }}
{{- else }}
{{- printf "%s-data" (include "pi-feishu.fullname" .) }}
{{- end }}
{{- end }}

{{- define "pi-feishu.workspaceClaim" -}}
{{- if .Values.workspace.persistence.existingClaim }}
{{- .Values.workspace.persistence.existingClaim }}
{{- else }}
{{- printf "%s-workspace" (include "pi-feishu.fullname" .) }}
{{- end }}
{{- end }}

{{- define "pi-feishu.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "pi-feishu.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "pi-feishu.clusterAdminBinding" -}}
{{- printf "%s-%s-admin" (include "pi-feishu.fullname" .) .Release.Namespace | trunc 63 | trimSuffix "-" }}
{{- end }}
