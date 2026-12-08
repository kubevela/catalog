"helm-repository": {
	type:        "component"
	description: "A Helm chart repository or OCI registry for Flux, for several HelmReleases to share by sourceRef."
	attributes: {
		workload: {
			definition: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
			}
			type: "helmrepositories.source.toolkit.fluxcd.io"
		}
		// Flux fetches nothing for an OCI registry and sets no conditions on it, so it is ready as it stands.
		status: {
			healthPolicy: #"""
				_oci: (context.output.spec.type & "oci") != _|_
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: _oci || len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_oci: (context.output.spec.type & "oci") != _|_
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				message: [
					if _oci {"Ready: an OCI registry is read when a HelmRelease pulls a chart from it"},
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if (context.output.spec.type & "oci") != _|_ {registry: context.output.spec.url}
				if context.output.status.artifact.revision != _|_ {revision: context.output.status.artifact.revision}
				if context.output.status.artifact.lastUpdateTime != _|_ {updated: context.output.status.artifact.lastUpdateTime}
				"""#
		}
	}
}

template: {
	_oci: parameter.url =~ "^oci://"

	output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "HelmRepository"
		metadata: name: context.name
		spec: {
			url:      parameter.url
			interval: parameter.interval
			if _oci {type: "oci"}
			if parameter.provider != "generic" {provider: parameter.provider}
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.certSecretRef != _|_ {certSecretRef: name: parameter.certSecretRef}
			if parameter.passCredentials {passCredentials: true}
			if parameter.suspend {suspend: true}
		}
	}

	errs: [
		if !_oci && parameter.provider != "generic" {"provider signs in to an OCI registry: give an oci:// url, or a secretRef for an https repository"},
		if _oci && parameter.passCredentials {"passCredentials is for an https repository whose charts live on another host"},
	]

	parameter: {
		// +usage=Repository URL: https:// for a chart repository with an index, or oci:// for charts in an OCI registry
		// +ui:label=URL
		// +ui:placeholder=https://stefanprodan.github.io/podinfo
		url: =~"^(https?|oci)://.+"
		// +usage=Secret in the component's namespace with the credentials: username and password, or a docker config for an OCI registry. A helm-repository or image-registry Config makes one
		// +ui:label=Secret
		// +ui:optionsFrom=configs:helm-repository,image-registry
		secretRef?: string
		// +usage=Secret in the component's namespace with a CA (ca.crt) and optionally a client certificate (tls.crt, tls.key) for the repository's TLS
		// +ui:advanced
		// +ui:label=Certificate Secret
		// +ui:type=SecretSelect
		certSecretRef?: string
		// +usage=Cloud identity to sign in to an OCI registry with, instead of a Secret: aws, azure or gcp
		// +ui:advanced
		// +ui:label=Provider
		provider: *"generic" | "aws" | "azure" | "gcp"
		// +usage=Send the repository's credentials on to the host serving the charts, when the index points elsewhere
		// +ui:advanced
		// +ui:label=Pass Credentials
		passCredentials: *false | bool
		// +usage=How often Flux fetches the index, such as 5m. Not used for an OCI registry
		// +ui:label=Interval
		// +ui:placeholder=5m
		interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Stop fetching the index, keeping the last one
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
