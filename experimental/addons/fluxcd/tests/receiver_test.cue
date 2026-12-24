import "vela/test"

_receiver: {
	definition: "../crates/fluxcd/v1alpha1/definitions/receiver"
	context: {name: "github", namespace: "flux-system"}
}

"a Receiver for GitHub pushes, reconciling a GitRepository": test.#ComponentRender & _receiver & {
	parameter: {type: "github", secretRef: "webhook-token", events: ["ping", "push"], resources: [{kind: "GitRepository", name: "platform"}]}
	expect: output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Receiver"
		metadata: name: "github"
		spec: {
			type: "github"
			secretRef: name: "webhook-token"
			events: ["ping", "push"]
			resources: [{kind: "GitRepository", name: "platform", namespace?: _|_, matchLabels?: _|_}]
			suspend?: _|_
		}
	}
}

"a Receiver for an image registry, reconciling labelled ImageRepositories in another namespace": test.#ComponentRender & _receiver & {
	parameter: {type: "harbor", secretRef: "harbor-token", resources: [{kind: "ImageRepository", namespace: "apps", matchLabels: registry: "harbor"}], suspend: true}
	expect: output: spec: {
		events?: _|_
		resources: [{kind: "ImageRepository", name: "*", namespace: "apps", matchLabels: registry: "harbor"}]
		suspend: true
	}
}

"a Receiver refuses no resources": test.#ComponentRender & _receiver & {
	parameter: {type: "generic", secretRef: "token", resources: []}
	expect: error: =~"resources"
}

"a Receiver refuses matchLabels beside a name": test.#ComponentRender & _receiver & {
	parameter: {type: "generic", secretRef: "token", resources: [{kind: "Kustomization", name: "apps", matchLabels: team: "web"}]}
	expect: error: =~"a resource with matchLabels selects by label: leave its name as \\*"
}

"a Receiver refuses a type it doesn't offer": test.#ComponentRender & _receiver & {
	parameter: {type: "generic-oidc", secretRef: "token", resources: [{kind: "Kustomization", name: "apps"}]}
	expect: error: =~#"parameter.type"#
}

"a Receiver is healthy once Ready, with its webhook path": test.#ComponentStatus & _receiver & {
	parameter: {type: "github", secretRef: "webhook-token", resources: [{kind: "GitRepository", name: "platform"}]}
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "Receiver initialized for path: /hook/abc"}]
		webhookPath: "/hook/abc"
	}
	expect: {healthy: true, message: "Ready", details: webhookPath: "/hook/abc"}
}

"a Receiver says why it isn't Ready": test.#ComponentStatus & _receiver & {
	parameter: {type: "github", secretRef: "webhook-token", resources: [{kind: "GitRepository", name: "platform"}]}
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "TokenNotFound", message: "unable to read token from secret 'flux-system/webhook-token'"},
		{type: "Reconciling", status: "True", reason: "ProgressingWithRetry"},
	]
	expect: {healthy: false, message: "unable to read token from secret 'flux-system/webhook-token'"}
}

"a Receiver waits for Flux before it reports": test.#ComponentStatus & _receiver & {
	parameter: {type: "github", secretRef: "webhook-token", resources: [{kind: "GitRepository", name: "platform"}]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Flux"}
}
