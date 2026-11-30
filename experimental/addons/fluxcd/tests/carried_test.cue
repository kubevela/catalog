import "vela/test"

// fluxcd 3.x's definitions, kept with their parameters and moved onto the APIs Flux 2.7 and later serve.

_helm: {
	definition: "../definitions/helm-release-def"
	context: {name: "redis", namespace: "apps"}
}

_kustomize: {
	definition: "../definitions/kustomize"
	context: {name: "podinfo", namespace: "apps"}
}

// A Kustomization for the kustomize traits to patch.
_ksWorkload: {
	apiVersion: "kustomize.toolkit.fluxcd.io/v1"
	kind:       "Kustomization"
	metadata: name: "podinfo"
	spec: {path: "./", sourceRef: {kind: "GitRepository", name: "podinfo"}}
}

"helm: a HelmRelease v2 from a HelmRepository v1": test.#ComponentRender & _helm & {
	parameter: {chart: "redis", version: "17.7.3", url: "https://charts.bitnami.com/bitnami", values: architecture: "standalone"}
	expect: {
		output: {
			apiVersion: "helm.toolkit.fluxcd.io/v2"
			kind:       "HelmRelease"
			spec: {
				chart: spec: {chart: "redis", version: "17.7.3", sourceRef: {kind: "HelmRepository", name: "redis"}, interval: "5m"}
				interval: "30s"
				timeout:  "10m"
				values: architecture: "standalone"
				install: remediation: retries: 3
				upgrade: remediation: retries: 3
			}
		}
		outputs: repo: {
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmRepository"
			spec: {url: "https://charts.bitnami.com/bitnami", interval: "5m"}
		}
	}
}

"helm: an OCI registry is a HelmRepository v1 of type oci": test.#ComponentRender & _helm & {
	parameter: {chart: "podinfo", repoType: "oci", url: "oci://ghcr.io/stefanprodan/charts"}
	expect: outputs: repo: {apiVersion: "source.toolkit.fluxcd.io/v1", kind: "HelmRepository", spec: type: "oci"}
}

"helm: a bucket is a Bucket v1": test.#ComponentRender & _helm & {
	parameter: {chart: "./charts/app", repoType: "oss", url: "oss-cn-hangzhou.aliyuncs.com", oss: bucketName: "charts"}
	expect: {
		outputs: repo: {apiVersion: "source.toolkit.fluxcd.io/v1", kind: "Bucket", spec: bucketName: "charts"}
		output: spec: chart: spec: sourceRef: kind: "Bucket"
	}
}

"helm: upgradeCRD replaces the chart's CRDs on upgrade": test.#ComponentRender & _helm & {
	parameter: {chart: "redis", url: "https://charts.bitnami.com/bitnami", upgradeCRD: true}
	expect: output: spec: upgrade: crds: "CreateReplace"
}

"kustomize: a Kustomization v1 from a GitRepository v1": test.#ComponentRender & _kustomize & {
	parameter: {url: "https://github.com/stefanprodan/podinfo", path: "./kustomize", git: branch: "master"}
	expect: {
		output: {apiVersion: "kustomize.toolkit.fluxcd.io/v1", spec: {path: "./kustomize", sourceRef: {kind: "GitRepository", name: "podinfo"}}}
		outputs: repo: {apiVersion: "source.toolkit.fluxcd.io/v1", kind: "GitRepository", spec: ref: branch: "master"}
	}
}

"kustomize: an OCI artifact is an OCIRepository v1": test.#ComponentRender & _kustomize & {
	parameter: {repoType: "oci", url: "oci://ghcr.io/stefanprodan/manifests/podinfo", path: "./", oci: tag: "latest"}
	expect: outputs: repo: {apiVersion: "source.toolkit.fluxcd.io/v1", kind: "OCIRepository", spec: ref: tag: "latest"}
}

"kustomize: image automation is on the image APIs v1": test.#ComponentRender & _kustomize & {
	parameter: {
		url:  "https://github.com/acme/apps"
		path: "./podinfo"
		git: branch: "main"
		imageRepository: {image: "ghcr.io/stefanprodan/podinfo", policy: semver: range: "^6"}
	}
	expect: outputs: {
		imageRepo: {apiVersion: "image.toolkit.fluxcd.io/v1", kind: "ImageRepository", spec: image: "ghcr.io/stefanprodan/podinfo"}
		imagePolicy: {apiVersion: "image.toolkit.fluxcd.io/v1", kind: "ImagePolicy", spec: policy: semver: range: "^6"}
		imageUpdate: {apiVersion: "image.toolkit.fluxcd.io/v1", kind: "ImageUpdateAutomation", spec: git: push: branch: "main"}
	}
}

"kustomize-patch: inline patches with their targets pass through": test.#TraitRender & {
	definition: "../definitions/kustomize-patch"
	context: {name: "podinfo", namespace: "apps"}
	workload: _ksWorkload
	parameter: patches: [{patch: "- op: replace\n  path: /spec/replicas\n  value: 3\n", target: {kind: "Deployment", name: "podinfo"}}]
	expect: output: spec: patches: [{patch: "- op: replace\n  path: /spec/replicas\n  value: 3\n", target: {kind: "Deployment", name: "podinfo"}}]
}

"kustomize-json-patch: each JSON6902 patch becomes the string Kustomization v1 takes": test.#TraitRender & {
	definition: "../definitions/json-patch"
	context: {name: "podinfo", namespace: "apps"}
	workload: _ksWorkload
	parameter: patchesJson: [{target: {kind: "Deployment", name: "podinfo"}, patch: [{op: "replace", path: "/spec/replicas", value: "3"}]}]
	expect: output: spec: patches: [{
		target: {kind: "Deployment", name: "podinfo"}
		patch: "- op: replace\n  path: /spec/replicas\n  value: \"3\"\n"
	}]
}

"kustomize-strategy-merge: each object becomes a strategic merge patch string": test.#TraitRender & {
	definition: "../definitions/strategy-merge"
	context: {name: "podinfo", namespace: "apps"}
	workload: _ksWorkload
	parameter: patchesStrategicMerge: [{apiVersion: "apps/v1", kind: "Deployment", metadata: name: "podinfo", spec: replicas: 3}]
	expect: output: spec: patches: [{patch: "apiVersion: apps/v1\nkind: Deployment\nmetadata:\n  name: podinfo\nspec:\n  replicas: 3\n", target?: _|_}]
}

"helm-labels: the labels go in a post-renderer patch string, as HelmRelease v2 takes it": test.#TraitRender & {
	definition: "../definitions/helm-labels"
	context: {name: "redis", namespace: "apps", appName: "shop"}
	workload: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: name: "redis", spec: chart: spec: chart: "redis"}
	parameter: {name: "redis-master", kind: "StatefulSet", labels: team: "payments"}
	expect: output: spec: postRenderers: [{kustomize: patches: [{
		patch: =~"kind: StatefulSet\nmetadata:\n  name: redis-master\n  namespace: apps\nspec:\n  template:\n    metadata:\n      labels:\n        app.oam.dev/component: redis\n        app.oam.dev/name: shop\n        team: payments\n"
	}]}]
}

"helm-labels: with no labels of its own it still labels the pods with the component and app": test.#TraitRender & {
	definition: "../definitions/helm-labels"
	context: {name: "redis", namespace: "apps", appName: "shop"}
	workload: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: name: "redis", spec: chart: spec: chart: "redis"}
	parameter: {}
	expect: output: spec: postRenderers: [{kustomize: patches: [{patch: =~"app.oam.dev/name: shop\n$"}]}]
}
