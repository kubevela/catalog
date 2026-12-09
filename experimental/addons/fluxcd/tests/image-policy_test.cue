import "vela/test"

_policy: {
	definition: "../crates/fluxcd/v1alpha1/definitions/image-policy"
	context: {name: "podinfo", namespace: "apps"}
}

"an ImagePolicy picking the newest semver tag": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "podinfo", semver: "^6"}
	expect: output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImagePolicy"
		metadata: name: "podinfo"
		spec: {
			imageRepositoryRef: {name: "podinfo"} @exact()
			policy: {semver: range: "^6"} @exact()
			filterTags?:             _|_
			digestReflectionPolicy?: _|_
			interval?:               _|_
			suspend?:                _|_
		}
	}
}

"an ImagePolicy over timestamped tags, numerically, with the number extracted": test.#ComponentRender & _policy & {
	parameter: {
		imageRepositoryRef: {name: "app", namespace: "flux-system"}
		orderBy:            "numerical"
		filterTags: {pattern: "^main-[a-f0-9]+-(?P<ts>[0-9]+)", extract: "$ts"}
	}
	expect: output: spec: {
		imageRepositoryRef: {name: "app", namespace: "flux-system"}
		policy: {numerical: order: "asc"} @exact()
		filterTags: {pattern: "^main-[a-f0-9]+-(?P<ts>[0-9]+)", extract: "$ts"}
	}
}

"an ImagePolicy picking alphabetically": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", orderBy: "alphabetical", order: "desc"}
	expect: output: spec: policy: {alphabetical: order: "desc"} @exact()
}

"an ImagePolicy following a tag's digest checks it on an interval": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", semver: ">=1.0.0", digestReflectionPolicy: "Always"}
	expect: output: spec: {digestReflectionPolicy: "Always", interval: "10m"}
}

"an ImagePolicy taking the digest once needs no interval": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", semver: ">=1.0.0", digestReflectionPolicy: "IfNotPresent"}
	expect: output: spec: {digestReflectionPolicy: "IfNotPresent", interval?: _|_}
}

"an ImagePolicy refuses a semver range with another order": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", orderBy: "alphabetical", semver: "^1"}
	expect: error: =~"semver"
}

"an ImagePolicy by semver needs a range": test.#ComponentRender & _policy & {
	parameter: imageRepositoryRef: name: "app"
	expect: error: =~"semver"
}

"an ImagePolicy refuses an interval unless it follows digests always": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", semver: "^1", interval: "5m"}
	expect: error: =~"interval"
}

"an ImagePolicy following digests takes its own interval": test.#ComponentRender & _policy & {
	parameter: {imageRepositoryRef: name: "app", semver: "^1", digestReflectionPolicy: "Always", interval: "5m"}
	expect: output: spec: interval: "5m"
}

"an ImagePolicy is healthy once Ready, with the image it picked": test.#ComponentStatus & _policy & {
	parameter: {imageRepositoryRef: name: "podinfo", semver: "^6"}
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "Latest image tag for ghcr.io/stefanprodan/podinfo resolved to 6.9.2"}]
		latestRef: {name: "ghcr.io/stefanprodan/podinfo", tag: "6.9.2", digest: "sha256:abc"}
	}
	expect: {healthy: true, message: "Ready", details: {latest: "ghcr.io/stefanprodan/podinfo:6.9.2", digest: "sha256:abc"}}
}

"an ImagePolicy says why it isn't Ready": test.#ComponentStatus & _policy & {
	parameter: {imageRepositoryRef: name: "podinfo", semver: "^9"}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "ReconciliationFailed", message: "unable to determine latest version from provided list"}]
	expect: {healthy: false, message: "unable to determine latest version from provided list"}
}

"an ImagePolicy reports Stalled ahead of Ready's message": test.#ComponentStatus & _policy & {
	parameter: {imageRepositoryRef: name: "podinfo", semver: "^6"}
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "InvalidPolicy", message: "invalid policy"},
		{type: "Stalled", status: "True", reason: "InvalidPolicy", message: "invalid semver range"},
	]
	expect: {healthy: false, message: "Stalled: invalid semver range"}
}
