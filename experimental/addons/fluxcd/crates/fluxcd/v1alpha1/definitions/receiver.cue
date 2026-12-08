receiver: {
	type:        "component"
	description: "A webhook that makes Flux reconcile its objects at once, when a Git host, an image registry or another system calls it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "notification.toolkit.fluxcd.io/v1"
				kind:       "Receiver"
			}
			type: "receivers.notification.toolkit.fluxcd.io"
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
				if context.output.status.webhookPath != _|_ {webhookPath: context.output.status.webhookPath}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Receiver"
		metadata: name: context.name
		spec: {
			type: parameter.type
			secretRef: name: parameter.secretRef
			if parameter.events != _|_ {events: parameter.events}
			resources: [for r in parameter.resources {
				kind: r.kind
				name: r.name
				if r.namespace != _|_ {namespace: r.namespace}
				if r.matchLabels != _|_ {matchLabels: r.matchLabels}
			}]
			if parameter.suspend {suspend: true}
		}
	}

	errs: [
		if len([for r in parameter.resources if r.matchLabels != _|_ if r.name != "*" {r}]) > 0 {"a resource with matchLabels selects by label: leave its name as *"},
	]

	parameter: {
		// +usage=Who calls the webhook, which decides how the call is checked: github (also Gitea), gitlab, bitbucket, an image registry (harbor, dockerhub, quay, gcr, nexus, acr), cdevents, or generic and generic-hmac for anything else
		// +ui:label=Type
		type: "generic" | "generic-hmac" | "github" | "gitlab" | "bitbucket" | "harbor" | "dockerhub" | "quay" | "gcr" | "nexus" | "acr" | "cdevents"
		// +usage=Secret in the component's namespace with the token key that callers sign or send with, and from which the webhook's path is made
		// +ui:label=Secret
		// +ui:type=SecretSelect
		secretRef: string
		// +usage=Events of the caller to act on, such as push. Default: every event
		// +ui:label=Events
		events?: [...string]
		// +usage=The Flux objects to reconcile on each call
		// +ui:label=Resources
		resources: [...{
			// +usage=Kind of the Flux object
			// +ui:label=Kind
			kind: "Bucket" | "GitRepository" | "Kustomization" | "HelmRelease" | "HelmChart" | "HelmRepository" | "ImageRepository" | "ImagePolicy" | "ImageUpdateAutomation" | "OCIRepository" | "ArtifactGenerator" | "ExternalArtifact"
			// +usage=Name of the object, or * with matchLabels
			// +ui:label=Name
			name: *"*" | string
			// +usage=Namespace of the object. Default: the component's
			// +ui:label=Namespace
			namespace?: string
			// +usage=Labels the objects must have, with name *
			// +ui:label=Match Labels
			matchLabels?: [string]: string
		}] & [_, ...]
		// +usage=Stop acting on calls
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
