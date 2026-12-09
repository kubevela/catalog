"image-repository": {
	type:        "component"
	description: "A container image repository Flux scans for tags, for ImagePolicies to pick the newest from."
	attributes: {
		workload: {
			definition: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImageRepository"
			}
			type: "imagerepositories.image.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: [if context.output.status.conditions != _|_ for c in context.output.status.conditions {c}]
				_ready: [for c in _conditions if c.type == "Ready" {c}]
				_stalled: [for c in _conditions if c.type == "Stalled" if c.status == "True" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _stalled if c.message != _|_ if c.message != "" {"Stalled: \(c.message)"},
					for c in _stalled if c.reason != _|_ {"Stalled: \(c.reason)"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.canonicalImageName != _|_ {image: context.output.status.canonicalImageName}
				if context.output.status.lastScanResult.tagCount != _|_ {tags: "\(context.output.status.lastScanResult.tagCount)"}
				if context.output.status.lastScanResult.scanTime != _|_ {scanned: context.output.status.lastScanResult.scanTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImageRepository"
		metadata: name: context.name
		spec: {
			image:    parameter.image
			interval: parameter.interval
			if parameter.provider != "generic" {provider: parameter.provider}
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.certSecretRef != _|_ {certSecretRef: name: parameter.certSecretRef}
			if parameter.exclusionList != _|_ {exclusionList: parameter.exclusionList}
			if parameter.suspend {suspend: true}
		}
	}

	parameter: {
		// +usage=Image to scan, without a tag or digest
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/stefanprodan/podinfo
		image: =~"^[a-zA-Z0-9.-]+(:[0-9]+)?(/[a-z0-9]+([._-]+[a-z0-9]+)*)*$"
		// +usage=Secret in the component's namespace with a docker config for the registry. An image-registry Config makes one
		// +ui:label=Secret
		// +ui:optionsFrom=configs:image-registry
		secretRef?: string
		// +usage=Secret in the component's namespace with a CA (ca.crt) and optionally a client certificate (tls.crt, tls.key) for the registry's TLS
		// +ui:advanced
		// +ui:label=Certificate Secret
		// +ui:type=SecretSelect
		certSecretRef?: string
		// +usage=Cloud identity to sign in to the registry with, instead of a Secret: aws, azure or gcp
		// +ui:advanced
		// +ui:label=Provider
		provider: *"generic" | "aws" | "azure" | "gcp"
		// +usage=Regular expressions of tags to leave out. Default: Flux's, which leaves out cosign signatures, the tags ending .sig
		// +ui:advanced
		// +ui:label=Exclusion List
		exclusionList?: [...string]
		// +usage=How often Flux scans the registry for tags, such as 5m
		// +ui:label=Interval
		// +ui:placeholder=5m
		interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Stop scanning, keeping the tags last found
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
