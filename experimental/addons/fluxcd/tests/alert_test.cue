import "vela/test"

_alert: {
	definition: "../crates/fluxcd/v1alpha1/definitions/alert"
	context: {name: "on-call", namespace: "flux-system"}
}

"an Alert sending errors from every Kustomization to a Provider": test.#ComponentRender & _alert & {
	parameter: {provider: "slack", severity: "error", eventSources: [{kind: "Kustomization"}]}
	expect: output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Alert"
		metadata: name: "on-call"
		spec: {
			providerRef: {name: "slack"} @exact()
			eventSeverity: "error"
			eventSources: [{kind: "Kustomization", name: "*", namespace?: _|_, matchLabels?: _|_}]
			inclusionList?: _|_
			exclusionList?: _|_
			eventMetadata?: _|_
			suspend?:       _|_
		}
	}
}

"an Alert on named and labelled sources, filtered, with metadata": test.#ComponentRender & _alert & {
	parameter: {
		provider: "slack"
		eventSources: [
			{kind: "HelmRelease", name: "podinfo", namespace: "apps"},
			{kind: "GitRepository", matchLabels: team: "web"},
		]
		inclusionList: [".*succeeded.*"]
		exclusionList: [".*no changes.*"]
		eventMetadata: cluster: "prod"
		suspend: true
	}
	expect: output: spec: {
		eventSeverity: "info"
		eventSources: [
			{kind: "HelmRelease", name: "podinfo", namespace: "apps"},
			{kind: "GitRepository", name: "*", matchLabels: team: "web"},
		]
		inclusionList: [".*succeeded.*"]
		exclusionList: [".*no changes.*"]
		eventMetadata: cluster: "prod"
		suspend: true
	}
}

"an Alert refuses matchLabels beside a name": test.#ComponentRender & _alert & {
	parameter: {provider: "slack", eventSources: [{kind: "Kustomization", name: "apps", matchLabels: team: "web"}]}
	expect: error: =~"an event source with matchLabels selects by label: leave its name as \\*"
}

"an Alert refuses no event sources": test.#ComponentRender & _alert & {
	parameter: {provider: "slack", eventSources: []}
	expect: error: =~"eventSources"
}

"an Alert refuses a kind Flux doesn't send events for": test.#ComponentRender & _alert & {
	parameter: {provider: "slack", eventSources: [{kind: "Deployment"}]}
	expect: error: =~"Deployment"
}

"an Alert has no status of its own, so it says what it sends where": test.#ComponentStatus & _alert & {
	parameter: {provider: "slack", severity: "error", eventSources: [{kind: "Kustomization"}, {kind: "HelmRelease"}]}
	observed: output: {}
	expect: {healthy: true, message: "Sends error events from 2 sources to slack", details: {provider: "slack", severity: "error"}}
}

"a suspended Alert says so": test.#ComponentStatus & _alert & {
	parameter: {provider: "slack", eventSources: [{kind: "Kustomization"}], suspend: true}
	observed: output: {}
	expect: {healthy: true, message: "Suspended: sends nothing to slack"}
}
