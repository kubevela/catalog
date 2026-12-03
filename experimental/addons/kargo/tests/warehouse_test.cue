import "vela/test"

_warehouse: {
	definition: "kargo/v1alpha1/warehouse"
	context: {name: "shop", namespace: "shop"}
}

"an image subscription, by default, newest by SemVer within a constraint": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", constraint: "^1.4.0"}}]
	expect: output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Warehouse"
		metadata: {name: "shop", namespace: "shop"}
		spec: {
			interval:              "5m"
			freightCreationPolicy: "Automatic"
			subscriptions: [{
				name: "web"
				image: {repoURL: "ghcr.io/example/shop", imageSelectionStrategy: "SemVer", constraint: "^1.4.0"} @exact()
			}] @exact()
			freightCreationCriteria?: _|_
		}
	}
}

"an image subscription with every filter": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{
		name: "web"
		image: {
			repoURL:  "ghcr.io/example/shop"
			strategy: "NewestBuild"
			allowTagsRegexes: ["^main-"]
			ignoreTagsRegexes: ["-rc$"]
			platform:       "linux/arm64"
			discoveryLimit: 5
		}
	}]
	expect: output: spec: subscriptions: [{image: {
		imageSelectionStrategy: "NewestBuild"
		allowTagsRegexes: ["^main-"]
		ignoreTagsRegexes: ["-rc$"]
		platform:       "linux/arm64"
		discoveryLimit: 5
	}}]
}

"a git subscription to a branch's newest commit, within some paths": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "config", git: {repoURL: "https://git.example.com/shop/config.git", branch: "main", includePaths: ["base/"]}}]
	expect: output: spec: subscriptions: [{
		name: "config"
		git: {repoURL: "https://git.example.com/shop/config.git", commitSelectionStrategy: "NewestFromBranch", branch: "main", includePaths: ["base/"]} @exact()
	}]
}

"a git subscription to tags within a SemVer constraint": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "config", git: {repoURL: "https://git.example.com/shop/config.git", strategy: "SemVer", constraint: "^2.0.0"}}]
	expect: output: spec: subscriptions: [{git: {commitSelectionStrategy: "SemVer", semverConstraint: "^2.0.0"}}]
}

"a chart subscription in an https repository names the chart": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "redis", chart: {repoURL: "https://charts.bitnami.com/bitnami", chart: "redis", constraint: "^20.0.0"}}]
	expect: output: spec: subscriptions: [{
		name: "redis"
		chart: {repoURL: "https://charts.bitnami.com/bitnami", name: "redis", semverConstraint: "^20.0.0"} @exact()
	}]
}

"a chart subscription in an OCI repository is the chart itself": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "kro", chart: repoURL: "oci://registry.k8s.io/kro/charts/kro"}]
	expect: output: spec: subscriptions: [{chart: {repoURL: "oci://registry.k8s.io/kro/charts/kro"} @exact()}]
}

"interval, manual Freight and a creation expression": test.#ComponentRender & _warehouse & {
	parameter: {
		subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}]
		interval:                "10m"
		freightCreation:         "Manual"
		freightCreationCriteria: "imageFrom('ghcr.io/example/shop').Tag != ''"
	}
	expect: output: spec: {
		interval:              "10m"
		freightCreationPolicy: "Manual"
		freightCreationCriteria: expression: "imageFrom('ghcr.io/example/shop').Tag != ''"
	}
}

"project puts the Warehouse in another Project's namespace": test.#ComponentRender & _warehouse & {
	parameter: {project: "shop-staging", subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}]}
	expect: output: metadata: namespace: "shop-staging"
}

"refuses a Warehouse with no subscriptions": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: []
	expect: error: =~"subscriptions"
}

"refuses a subscription that watches nothing": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web"}]
	expect: error: =~"subscriptions.0"
}

"refuses an image subscription with no repository": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: constraint: "^1.4.0"}]
	expect: error: =~"repoURL"
}

"refuses a subscription that watches two kinds at once": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop", git: repoURL: "https://git.example.com/shop/config.git"}]
	expect: error: =~"not allowed"
}

"refuses the type field of the flat subscription shape": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", type: "image", image: repoURL: "ghcr.io/example/shop"}]
	expect: error: =~"type: field not allowed"
}

"refuses an image subscription with a git subscription's fields": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", branch: "main"}}]
	expect: error: =~"branch: field not allowed"
}

"refuses a git strategy on an image subscription": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", strategy: "NewestFromBranch"}}]
	expect: error: =~"strategy"
}

"refuses a git subscription with an image subscription's platform": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "config", git: {repoURL: "https://git.example.com/shop/config.git", platform: "linux/amd64"}}]
	expect: error: =~"platform: field not allowed"
}

"refuses a chart name on an image subscription": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", chart: "shop"}}]
	expect: error: =~"chart: field not allowed"
}

"refuses two subscriptions of one name": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}, {name: "web", image: repoURL: "ghcr.io/example/admin"}]
	expect: error: =~"subscription name web is used twice"
}

"refuses an ssh Git URL, which Kargo is dropping": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "config", git: repoURL: "git@github.com:example/config.git"}]
	expect: error: =~"git@github.com:example/config.git"
}

"refuses an https chart repository without the chart's name": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "redis", chart: repoURL: "https://charts.bitnami.com/bitnami"}]
	expect: error: =~"subscription redis: an https chart repository needs chart, the chart's name"
}

"refuses a chart name with an OCI repository, which names the chart itself": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "kro", chart: {repoURL: "oci://registry.k8s.io/kro/charts/kro", chart: "kro"}}]
	expect: error: =~"subscription kro: an oci:// repoURL is the chart itself: leave chart unset"
}

"refuses an interval that is not a duration": test.#ComponentRender & _warehouse & {
	parameter: {subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}], interval: "daily"}
	expect: error: =~"daily"
}

"healthy once Kargo reaches its sources, with the newest Freight and what it found": test.#ComponentStatus & _warehouse & {
	parameter: subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}]
	observed: output: status: {
		conditions: [
			{type: "Ready", status: "True", reason: "Reconciled"},
			{type: "Healthy", status: "True", reason: "Healthy"},
		]
		lastFreightID: "f7e3a1c0d9b8"
		discoveredArtifacts: images: [{repoURL: "ghcr.io/example/shop", subscriptionName: "web", references: [{tag: "1.4.2", digest: "sha256:aa"}, {tag: "1.4.1", digest: "sha256:bb"}]}]
	}
	expect: {
		healthy: true
		message: "Ready, newest Freight f7e3a1c0d9b8"
		details: {lastFreight: "f7e3a1c0d9b8", images: "2"}
	}
}

"not healthy while it cannot reach a source, saying why": test.#ComponentStatus & _warehouse & {
	parameter: subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}]
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "DiscoveryFailed", message: "error discovering artifacts: unauthorized"},
		{type: "Healthy", status: "False", reason: "DiscoveryFailed", message: "error discovering artifacts: unauthorized"},
	]
	expect: {healthy: false, message: "DiscoveryFailed: error discovering artifacts: unauthorized"}
}

"waiting before Kargo reports": test.#ComponentStatus & _warehouse & {
	parameter: subscriptions: [{name: "web", image: repoURL: "ghcr.io/example/shop"}]
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Kargo"}
}

"a git subscription's default strategy is the newest commit on its branch, a chart's has none": test.#ComponentRender & _warehouse & {
	parameter: subscriptions: [{name: "config", git: repoURL: "https://git.example.com/shop/config.git"}, {name: "kro", chart: repoURL: "oci://registry.k8s.io/kro/charts/kro"}]
	expect: output: spec: subscriptions: [
		{name: "config", git: {repoURL: "https://git.example.com/shop/config.git", commitSelectionStrategy: "NewestFromBranch"} @exact()},
		{name: "kro", chart: {repoURL: "oci://registry.k8s.io/kro/charts/kro"} @exact()},
	]
}
