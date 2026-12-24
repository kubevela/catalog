alert: {
	type:        "component"
	description: "Which Flux events go to a Provider: by the kind, name or labels of the objects sending them, and by severity."
	attributes: {
		workload: {
			definition: {
				apiVersion: "notification.toolkit.fluxcd.io/v1"
				kind:       "Alert"
			}
			type: "alerts.notification.toolkit.fluxcd.io"
		}
		// Flux sets no status on an Alert: it is used as written, so the message and details say what it sends where.
		status: {
			customStatus: #"""
				_provider: context.output.spec.providerRef.name
				_count: [if len(context.output.spec.eventSources) == 1 {"1 source"}, "\(len(context.output.spec.eventSources)) sources"][0]
				message: [
					if (context.output.spec.suspend & true) != _|_ {"Suspended: sends nothing to \(_provider)"},
					"Sends \(context.output.spec.eventSeverity) events from \(_count) to \(_provider)",
				][0]
				"""#
			details: #"""
				provider: context.output.spec.providerRef.name
				severity: context.output.spec.eventSeverity
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Alert"
		metadata: name: context.name
		spec: {
			providerRef: name: parameter.provider
			eventSeverity: parameter.severity
			eventSources: [for s in parameter.eventSources {
				kind: s.kind
				name: s.name
				if s.namespace != _|_ {namespace: s.namespace}
				if s.matchLabels != _|_ {matchLabels: s.matchLabels}
			}]
			if parameter.inclusionList != _|_ {inclusionList: parameter.inclusionList}
			if parameter.exclusionList != _|_ {exclusionList: parameter.exclusionList}
			if parameter.eventMetadata != _|_ {eventMetadata: parameter.eventMetadata}
			if parameter.suspend {suspend: true}
		}
	}

	errs: [
		if len([for s in parameter.eventSources if s.matchLabels != _|_ if s.name != "*" {s}]) > 0 {"an event source with matchLabels selects by label: leave its name as *"},
	]

	parameter: {
		// +usage=Name of the Provider in the component's namespace to send to
		// +ui:label=Provider
		// +ui:placeholder=slack-alerts
		provider: string
		// +usage=Which events to send: info sends every event, error only the failures
		// +ui:label=Severity
		severity: *"info" | "error"
		// +usage=The Flux objects whose events to send
		// +ui:label=Event Sources
		eventSources: [...{
			// +usage=Kind of the Flux object
			// +ui:label=Kind
			kind: "Bucket" | "GitRepository" | "Kustomization" | "HelmRelease" | "HelmChart" | "HelmRepository" | "ImageRepository" | "ImagePolicy" | "ImageUpdateAutomation" | "OCIRepository" | "ArtifactGenerator" | "ExternalArtifact"
			// +usage=Name of the object, or * for every object of the kind
			// +ui:label=Name
			name: *"*" | string
			// +usage=Namespace of the objects. Default: the component's
			// +ui:label=Namespace
			namespace?: string
			// +usage=Labels the objects must have, with name *
			// +ui:label=Match Labels
			matchLabels?: [string]: string
		}] & [_, ...]
		// +usage=Regular expressions an event's message must match one of to be sent
		// +ui:advanced
		// +ui:label=Inclusion List
		inclusionList?: [...string]
		// +usage=Regular expressions of event messages to drop, ahead of the inclusion list
		// +ui:advanced
		// +ui:label=Exclusion List
		exclusionList?: [...string]
		// +usage=Metadata added to every event sent, such as the cluster's name
		// +ui:advanced
		// +ui:label=Event Metadata
		eventMetadata?: [string]: string
		// +usage=Stop sending, dropping events meanwhile
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
