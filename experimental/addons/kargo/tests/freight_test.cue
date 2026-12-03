import "vela/test"

_freight: {
	definition: "kargo/v1alpha1/freight"
	context: {name: "release", namespace: "shop"}
	crds: ["crds/kargo.yaml"]
}

// A Stage as Kargo leaves it after promoting Freight from two Warehouses.
_prodBare: {
	apiVersion: "kargo.akuity.io/v1alpha1"
	kind:       "Stage"
	metadata: name: "prod"
	spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
}

_prod: _prodBare & {
	status: freightHistory: [{
		id: "c0ffee"
		items: {
			"Warehouse/shop": {
				name: "f7e3a1c0d9b8"
				origin: {kind: "Warehouse", name: "shop"}
				images: [{repoURL: "ghcr.io/example/shop", tag: "1.4.2", digest: "sha256:aa11", subscriptionName: "web"}]
				charts: [{repoURL: "oci://ghcr.io/example/charts/shop", version: "0.9.0", subscriptionName: "chart"}]
			}
			"Warehouse/config": {
				name: "a1b2c3d4e5f6"
				origin: {kind: "Warehouse", name: "config"}
				commits: [{repoURL: "https://git.example.com/shop/config.git", id: "9f8e7d", branch: "main", subscriptionName: "config"}]
			}
		}
	}, {
		id: "older"
		items: "Warehouse/shop": {name: "0ld", images: [{repoURL: "ghcr.io/example/shop", tag: "1.4.1", digest: "sha256:bb22", subscriptionName: "web"}]}
	}]
}

"the Stage's current Freight, its images, charts and commits by subscription name": test.#SourceExec & _freight & {
	parameter: stage: "prod"
	resources: [_prod]
	expect: {
		output: {
			stage: "prod"
			freight: {shop: "f7e3a1c0d9b8", config: "a1b2c3d4e5f6"} @exact()
			images: {
				web: {repoURL: "ghcr.io/example/shop", tag: "1.4.2", digest: "sha256:aa11", reference: "ghcr.io/example/shop:1.4.2"} @exact()
			}
			charts: {
				chart: {repoURL: "oci://ghcr.io/example/charts/shop", name: "", version: "0.9.0"} @exact()
			}
			commits: {
				config: {repoURL: "https://git.example.com/shop/config.git", id: "9f8e7d", branch: "main", tag: ""} @exact()
			}
		}
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "Stage", metadata: {name: "prod", namespace: "shop"}}}]
	}
}

"warehouse narrows it to one Warehouse's Freight": test.#SourceExec & _freight & {
	parameter: {stage: "prod", warehouse: "config"}
	resources: [_prod]
	expect: output: {
		freight: {config: "a1b2c3d4e5f6"} @exact()
		images: {} @exact()
		commits: config: id: "9f8e7d"
	}
}

"an unnamed subscription is keyed by its repository": test.#SourceExec & _freight & {
	parameter: stage: "dev"
	resources: [{
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: name: "dev"
		spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
		status: freightHistory: [{items: "Warehouse/shop": {name: "f1", images: [{repoURL: "ghcr.io/example/shop", tag: "1.4.2", digest: "sha256:aa11"}]}}]
	}]
	expect: output: images: "ghcr.io/example/shop": tag: "1.4.2"
}

"fails while the Stage has no Freight, naming it": test.#SourceExec & _freight & {
	parameter: stage: "prod"
	resources: [_prodBare]
	expect: error: =~"Stage prod in shop has no Freight yet"
}

"fails for a Stage that does not exist": test.#SourceExec & _freight & {
	parameter: stage: "absent"
	expect: error:    =~"not found"
}

"caches per namespace for a minute, and fails rather than serve a stale version": test.#SourceExec & _freight & {
	parameter: stage: "prod"
	resources: [_prod]
	expect: storage: {ttl: "1m", onStaleFailure: "fail", keyInputs: ["namespace"]}
}

"fails while the Stage has no Freight from the named Warehouse": test.#SourceExec & _freight & {
	parameter: {stage: "prod", warehouse: "images"}
	resources: [_prod]
	expect: error: =~"Stage prod in shop has no Freight from Warehouse images yet"
}
