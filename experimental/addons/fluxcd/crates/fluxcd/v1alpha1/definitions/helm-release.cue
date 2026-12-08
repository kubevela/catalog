"helm-release": {
	type:        "component"
	description: "A Helm chart installed and kept up to date by Flux: a HelmRelease, from a chart repository or OCI registry it adds, or from a source you already have."
	attributes: {
		workload: {
			definition: {
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
			}
			type: "helmreleases.helm.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				_source: [if context.outputs.source.status.conditions != _|_ for c in context.outputs.source.status.conditions if c.type == "Ready" if c.status == "False" {c}]
				message: [
					for c in _source if c.message != _|_ {"Source: \(c.message)"},
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.history[0].chartName != _|_ {chart: context.output.status.history[0].chartName}
				if context.output.status.history[0].chartVersion != _|_ {version: context.output.status.history[0].chartVersion}
				if context.output.status.history[0].appVersion != _|_ {appVersion: context.output.status.history[0].appVersion}
				if context.output.status.storageNamespace != _|_ {releaseNamespace: context.output.status.storageNamespace}
				if context.output.status.lastAttemptedRevision != _|_ {lastAttemptedRevision: context.output.status.lastAttemptedRevision}
				"""#
		}
	}
}

template: {
	// CUE's && doesn't short-circuit, so each test of an optional field reads it only once it is there.
	_inline: parameter.repoURL != _|_
	_oci: [if parameter.repoURL != _|_ if parameter.repoURL =~ "^oci://" {true}, false][0]
	_exact: [if parameter.version != _|_ if parameter.version =~ "^v?[0-9]+\\.[0-9]+\\.[0-9]+([-+][0-9A-Za-z.+-]*)?$" {true}, false][0]
	// An OCIRepository or ExternalArtifact holds one chart at one version, so the release names it whole, by chartRef.
	_chartRef: _oci || [if parameter.sourceRef != _|_ if parameter.sourceRef.kind == "OCIRepository" || parameter.sourceRef.kind == "ExternalArtifact" {true}, false][0]

	output: {
		apiVersion: "helm.toolkit.fluxcd.io/v2"
		kind:       "HelmRelease"
		metadata: name: context.name
		spec: {
			interval: parameter.interval
			if _chartRef {
				chartRef: {
					if _inline {
						kind: "OCIRepository"
						name: context.name
					}
					if !_inline {
						kind: parameter.sourceRef.kind
						name: parameter.sourceRef.name
						if parameter.sourceRef.namespace != _|_ {namespace: parameter.sourceRef.namespace}
					}
				}
			}
			if !_chartRef {
				chart: spec: {
					chart:   parameter.chart
					version: *parameter.version | "*"
					if _inline {sourceRef: {kind: "HelmRepository", name: context.name}}
					if !_inline {
						sourceRef: {
							kind: parameter.sourceRef.kind
							name: parameter.sourceRef.name
							if parameter.sourceRef.namespace != _|_ {namespace: parameter.sourceRef.namespace}
						}
					}
					interval: parameter.interval
				}
			}
			if parameter.releaseName != _|_ {releaseName: parameter.releaseName}
			if parameter.targetNamespace != _|_ {
				targetNamespace:  parameter.targetNamespace
				storageNamespace: parameter.targetNamespace
			}
			if parameter.timeout != _|_ {timeout: parameter.timeout}
			if parameter.suspend {suspend: true}
			if parameter.dependsOn != _|_ {dependsOn: [for d in parameter.dependsOn {name: d}]}
			install: {
				crds: parameter.crds
				if parameter.createNamespace {createNamespace: true}
				remediation: retries: parameter.retries
			}
			upgrade: {
				crds: parameter.crds
				remediation: retries: parameter.retries
			}
			if parameter.values != _|_ {values: parameter.values}
			if parameter.valuesFrom != _|_ {valuesFrom: parameter.valuesFrom}
		}
	}

	outputs: {
		if _inline && !_oci {
			source: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
				metadata: name: context.name
				spec: {
					url:      parameter.repoURL
					interval: parameter.interval
					if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
				}
			}
		}
		if _oci {
			source: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "OCIRepository"
				metadata: name: context.name
				spec: {
					url:      "\(parameter.repoURL)/\(parameter.chart)"
					interval: parameter.interval
					if _exact {ref: tag: parameter.version}
					if !_exact {ref: semver: *parameter.version | "*"}
					layerSelector: {mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip", operation: "copy"}
					if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
				}
			}
		}
	}

	errs: [
		if parameter.repoURL != _|_ && parameter.sourceRef != _|_ {"give the chart's repoURL or a sourceRef, not both"},
		if parameter.repoURL == _|_ && parameter.sourceRef == _|_ {"give the chart's repoURL, or a sourceRef to a Flux source you already have"},
		if parameter.secretRef != _|_ && parameter.sourceRef != _|_ {"secretRef is for the repoURL's source: set credentials on the source sourceRef names"},
	]

	parameter: {
		// +usage=Chart name in the repository or OCI registry, or the chart's path in a GitRepository or Bucket source
		// +ui:label=Chart
		// +ui:placeholder=podinfo
		chart: string
		// +usage=Chart version: exact, or a semver range such as ^6 that Flux upgrades within as new charts are published. Default: the newest
		// +ui:label=Version
		// +ui:placeholder=6.9.2
		version?: string
		// +usage=Helm repository (https://) or OCI registry (oci://) holding the chart. Flux gets a source of its own for it, named after the component
		// +ui:label=Repository URL
		// +ui:placeholder=https://stefanprodan.github.io/podinfo
		repoURL?: =~"^(https?|oci)://.+"
		// +usage=A Flux source already in the cluster to take the chart from, instead of repoURL
		// +ui:label=Source
		sourceRef?: {
			// +usage=Kind of the source. An OCIRepository, or an ExternalArtifact an ArtifactGenerator made, holds the chart itself, at one version
			// +ui:label=Kind
			kind: *"HelmRepository" | "GitRepository" | "Bucket" | "OCIRepository" | "ExternalArtifact"
			// +usage=Name of the source
			// +ui:label=Name
			name: string
			// +usage=Namespace of the source. Default: the component's
			// +ui:label=Namespace
			namespace?: string
		}
		// +usage=Secret in the component's namespace with credentials for the repoURL: username and password, or a docker config for an OCI registry. A helm-repository or image-registry Config makes one
		// +ui:label=Secret
		// +ui:optionsFrom=configs:helm-repository,image-registry
		secretRef?: string
		// +usage=How often Flux checks for a new chart and corrects drift, such as 10m or 1h
		// +ui:label=Interval
		// +ui:placeholder=10m
		interval: *"10m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Helm release name. Default: the component's name, prefixed with the target namespace when one is set
		// +ui:advanced
		// +ui:label=Release Name
		releaseName?: string
		// +usage=Namespace to install the chart's objects into, where the release is kept too. Default: the component's
		// +ui:label=Target Namespace
		targetNamespace?: string
		// +usage=Create the target namespace if it does not exist
		// +ui:advanced
		// +ui:label=Create Namespace
		createNamespace: *false | bool
		// +usage=Chart values, as YAML
		// +ui:label=Values
		// +ui:type=YAML
		values?: {...}
		// +usage=ConfigMaps and Secrets in the component's namespace to read values from, merged in order before values
		// +ui:advanced
		// +ui:label=Values From
		valuesFrom?: [...{
			// +usage=ConfigMap or Secret
			// +ui:label=Kind
			kind: "ConfigMap" | "Secret"
			// +usage=Its name
			// +ui:label=Name
			name: string
			// +usage=Key holding the values. Default: values.yaml
			// +ui:label=Values Key
			valuesKey?: string
			// +usage=Dotted path to merge a single value at, such as image.tag. Default: the values' root
			// +ui:label=Target Path
			targetPath?: string
			// +usage=Go on without it when it is missing
			// +ui:label=Optional
			optional?: bool
		}]
		// +usage=What Helm does with the chart's crds/ directory on install and upgrade: CreateReplace keeps them up to date, Create only adds new ones, Skip leaves them alone
		// +ui:advanced
		// +ui:label=CRDs
		crds: *"CreateReplace" | "Create" | "Skip"
		// +usage=Times Flux retries a failed install or upgrade, rolling back between upgrade attempts
		// +ui:advanced
		// +ui:label=Retries
		retries: *3 | int & >=0
		// +usage=How long Helm waits for the chart's objects, such as 5m. Default: Flux's, 5m
		// +ui:advanced
		// +ui:label=Timeout
		timeout?: =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Other HelmReleases in the component's namespace that must be ready first
		// +ui:advanced
		// +ui:label=Depends On
		dependsOn?: [...string]
		// +usage=Stop reconciling the release, leaving it as it is
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
