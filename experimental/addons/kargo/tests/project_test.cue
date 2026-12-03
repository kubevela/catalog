import "vela/test"

_project: {
	definition: "kargo/v1alpha1/project"
	context: {name: "shop-project", namespace: "shop"}
}

"a Project named for the Application's namespace, which it keeps when the Project goes": test.#ComponentRender & _project & {
	expect: {
		output: {
			apiVersion: "kargo.akuity.io/v1alpha1"
			kind:       "Project"
			metadata: {
				name: "shop"
				annotations: "kargo.akuity.io/keep-namespace": "true"
			}
		}
		outputs: {}
	}
}

"a Project of another name owns its own namespace, and Kargo deletes it with the Project": test.#ComponentRender & _project & {
	parameter: name: "shop-staging"
	expect: output: metadata: {
		name: "shop-staging"
		annotations: "kargo.akuity.io/keep-namespace"?: _|_
	}
}

"promotion policies auto-promote named stages, or those a selector matches": test.#ComponentRender & _project & {
	parameter: promotionPolicies: [
		{stage: "dev"},
		{stageSelector: {name: "regex:^qa-.*$"}, autoPromotion: false},
		{stageSelector: matchLabels: tier: "test"},
	]
	expect: outputs: config: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "ProjectConfig"
		metadata: {name: "shop", namespace: "shop"}
		spec: promotionPolicies: [
			{stage: "dev", autoPromotionEnabled: true},
			{stageSelector: {name: "regex:^qa-.*$"}, autoPromotionEnabled: false},
			{stageSelector: matchLabels: tier: "test", autoPromotionEnabled: true},
		]
	}
}

"webhook receivers name their provider and the Secret holding its token": test.#ComponentRender & _project & {
	parameter: webhookReceivers: [
		{name: "gitea", provider: "gitea", secret: "gitea-webhook"},
		{name: "ghcr", provider: "github", secret: "github-webhook"},
	]
	expect: outputs: config: spec: webhookReceivers: [
		{name: "gitea", gitea: secretRef: name: "gitea-webhook"},
		{name: "ghcr", github: secretRef: name: "github-webhook"},
	]
}

"freight and stage links": test.#ComponentRender & _project & {
	parameter: {
		freightLinks: [{title: "Release notes", url: "https://git.example.com/shop/releases"}]
		stageLinks: [{title: "Grafana", url: "https://grafana.example.com/d/shop", description: "Dashboards"}]
	}
	expect: outputs: config: spec: {
		freightLinks: [{title: "Release notes", url: "https://git.example.com/shop/releases"}]
		stageLinks: [{title: "Grafana", url: "https://grafana.example.com/d/shop", description: "Dashboards"}]
	}
}

"refuses a promotion policy with both a stage and a selector": test.#ComponentRender & _project & {
	parameter: promotionPolicies: [{stage: "dev", stageSelector: name: "dev"}]
	expect: error: =~"promotion policy 0 needs exactly one of stage or stageSelector"
}

"refuses a promotion policy with neither": test.#ComponentRender & _project & {
	parameter: promotionPolicies: [{autoPromotion: true}]
	expect: error: =~"promotion policy 0 needs exactly one of stage or stageSelector"
}

"refuses a webhook receiver of a provider Kargo has none for": test.#ComponentRender & _project & {
	parameter: webhookReceivers: [{name: "svn", provider: "svn", secret: "svn-webhook"}]
	expect: error: =~"svn"
}

"refuses a Project name that is not a namespace name": test.#ComponentRender & _project & {
	parameter: name: "Shop"
	expect: error:   =~"Shop"
}

"healthy once Kargo has set up the Project, with its warehouses and stages counted": test.#ComponentStatus & _project & {
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Synced", message: "Project is synced and ready for use"}]
		stats: {
			warehouses: {count: 1, health: healthy: 1}
			stages: {count: 3, health: healthy: 2}
		}
	}
	expect: {
		healthy: true
		message: "Ready: 1 warehouse, 3 stages (2 healthy)"
		details: {warehouses: "1", stages: "3", healthyStages: "2"}
	}
}

"not healthy when its namespace is not a Project namespace, saying so": test.#ComponentStatus & _project & {
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "SyncFailed", message: "failed to sync Project \"shop\" with namespace \"shop\": namespace already exists and is not labeled as a Project namespace"}]
	expect: {healthy: false, message: =~"^SyncFailed: failed to sync Project .*not labeled as a Project namespace$"}
}

"not healthy while the ProjectConfig is refused": test.#ComponentStatus & _project & {
	parameter: promotionPolicies: [{stage: "dev"}]
	observed: {
		output: status: conditions: [{type: "Ready", status: "True", reason: "Synced"}]
		outputs: config: status: conditions: [{type: "Ready", status: "False", reason: "InvalidWebhookReceiver", message: "secret gitea-webhook not found"}]
	}
	expect: {healthy: false, message: "ProjectConfig InvalidWebhookReceiver: secret gitea-webhook not found"}
}

"waiting before Kargo reports": test.#ComponentStatus & _project & {
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Kargo"}
}
