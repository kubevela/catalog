"oci-repository": {
	type:        "component"
	description: "An OCI artifact Flux pulls, such as manifests pushed with flux push artifact or a Helm chart, for Kustomizations or HelmReleases to share by sourceRef."
	attributes: {
		workload: {
			definition: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "OCIRepository"
			}
			type: "ocirepositories.source.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.artifact.revision != _|_ {revision: context.output.status.artifact.revision}
				if context.output.status.artifact.lastUpdateTime != _|_ {updated: context.output.status.artifact.lastUpdateTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "OCIRepository"
		metadata: name: context.name
		spec: {
			url:      parameter.url
			interval: parameter.interval
			ref: [
				if parameter.digest != _|_ {{digest: parameter.digest}},
				if parameter.semver != _|_ {{semver: parameter.semver}},
				{tag: parameter.tag},
			][0]
			// A HelmRelease's chartRef needs the chart's own layer, not the whole artifact.
			if parameter.helmChart {
				layerSelector: {mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip", operation: "copy"}
			}
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.provider != "generic" {provider: parameter.provider}
		}
	}

	parameter: {
		// +usage=Artifact URL
		// +ui:label=URL
		// +ui:placeholder=oci://ghcr.io/stefanprodan/manifests/podinfo
		url: =~"^oci://.+"
		// +usage=Tag to pull, when no semver or digest is given
		// +ui:label=Tag
		tag: *"latest" | string
		// +usage=Semver range of tags to follow, such as ^6
		// +ui:label=Semver
		semver?: string
		// +usage=Digest to pull, ahead of tag and semver
		// +ui:label=Digest
		digest?: =~"^sha256:[a-f0-9]{64}$"
		// +usage=The artifact is a Helm chart, for a HelmRelease's sourceRef of kind OCIRepository
		// +ui:label=Helm Chart
		helmChart: *false | bool
		// +usage=Secret in the component's namespace with a docker config for the registry. An image-registry Config makes one
		// +ui:label=Secret
		// +ui:optionsFrom=configs:image-registry
		secretRef?: string
		// +usage=Cloud identity to sign in to the registry with, instead of a Secret: aws, azure or gcp
		// +ui:advanced
		// +ui:label=Provider
		provider: *"generic" | "aws" | "azure" | "gcp"
		// +usage=How often Flux checks the registry, such as 5m
		// +ui:label=Interval
		// +ui:placeholder=5m
		interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
	}
}
