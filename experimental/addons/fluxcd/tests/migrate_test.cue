import "vela/test"

// An upgrade from 3.0.3 that takes over its objects, as the docs give it.
_from3x: {
	addon:           ".."
	previousVersion: "3.0.3"
	parameter: migration: enabled: true
}

// The Job moving the CRDs through Flux 2.6's and 2.7's storage versions.
_hops: name: =~"^fluxcd-crd-hops-[0-9a-f]{10}$"

"a fresh install runs no migrations and no CRD hops": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"fluxcd-migrate-access"?:  _|_
			"fluxcd-migrations"?:      _|_
			"fluxcd-crd-hops-access"?: _|_
		}
		application: spec: {
			components: [{name: =~"^(fluxcd-migrate|fluxcd-crd-hops)"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade within 4.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "4.0.0"
	expect: {
		components: "fluxcd-migrations"?: _|_
		application: spec: {
			components: [{name: =~"^fluxcd-crd-hops"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade from 3.x without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.3"
	expect: error: =~"upgrading from fluxcd 3.x, which applied Flux's manifests itself: the chart can't install over them.*Set migration.enabled=true"
}

"an upgrade from 3.x with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.3"
	parameter: chartInstall: false
	expect: {
		components: "fluxcd-migrations"?: _|_
		application: spec: {
			components: [{name: =~"^fluxcd-crd-hops"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade from 3.x stops the old controllers and takes over before the chart, and cleans up after it": _from3x & test.#AddonRender & {
	expect: {
		components: "fluxcd-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-3x":       =~"kind: detect"
				"installed-by-3x": =~"kind: guard"
				"stop-3x":         =~"kind: migration"
				"takeover-3x":     =~"\\nafter: stop-3x\\n"
				"clean-up-3x":     =~"\\nphase: post\\n"
			}
		}]
		application: spec: workflow: {
			steps: [
				{name: "migrate-pre", properties: policies: ["deploy-fluxcd", "fluxcd-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-fluxcd", "fluxcd-install"]},
				{name: "migrate-post", properties: policies: ["deploy-fluxcd", "fluxcd-migrate-post"]},
			] @contains()
		}
	}
}

"the deploy step of an upgrade from 3.x runs the CRD hops before the chart": _from3x & test.#AddonRender & {
	expect: {
		application: spec: policies: [{
			name: "fluxcd-install"
			type: "override"
			properties: selector: ["fluxcd", "fluxcd-crd-hops-access", =~"^fluxcd-crd-hops-[0-9a-f]{10}$", "fluxcd-migrate"]
		}] @contains()
		components: fluxcd: dependsOn: [=~"^fluxcd-crd-hops-[0-9a-f]{10}$"] @contains()
	}
}

"the CRD hops fetch Flux 2.6's and 2.7's CRDs pinned, run flux migrate after each, and retry until they succeed": _from3x & test.#AddonRender & {
	expect: application: spec: components: [_hops & {
		type: "task"
		dependsOn: ["fluxcd-crd-hops-access"]
		properties: {
			image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			cmd: ["sh", "-c", =~"(?s)/work/flux migrate --yes.*source-controller@v1[.]6[.]2.*helm-controller@v1[.]3[.]0.*image-automation-controller@v0[.]41[.]2.*source-controller@v1[.]7[.]4.*helm-controller@v1[.]4[.]5.*image-automation-controller@v1[.]0[.]4.*hop flux-2[.]6\\s+hop flux-2[.]7"]
			env: [{name: "URL", value: "https://github.com/fluxcd"}] @contains()
		}
		traits: [{type: "json-patch", properties: operations: [
			{op: "add", path: "/spec/backoffLimit", value: 1000},
			{op: "add", path: "/spec/template/spec/initContainers", value: [{image: =~"^ghcr.io/fluxcd/flux-cli:v2[.]10[.]0@sha256:[0-9a-f]{64}$"}]},
		] @contains()}] @contains()
	}] @contains()
}

"fluxReleasesURL points the CRD hops at a mirror, and imageRegistry moves the flux CLI": _from3x & test.#AddonRender & {
	parameter: {
		fluxReleasesURL: "https://mirror.example/fluxcd/"
		imageRegistry:   "registry.example.com/"
	}
	expect: application: spec: components: [_hops & {
		properties: env: [{name: "URL", value: "https://mirror.example/fluxcd"}] @contains()
		traits: [{type: "json-patch", properties: operations: [
			{path: "/spec/template/spec/initContainers", value: [{image: =~"^registry[.]example[.]com/fluxcd/flux-cli:v2[.]10[.]0@sha256:"}]},
		] @contains()}] @contains()
	}] @contains()
}

"the CRD hops may rewrite Flux's objects and their CRDs, and nothing else": _from3x & test.#AddonRender & {
	expect: components: "fluxcd-crd-hops-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["source.toolkit.fluxcd.io", "helm.toolkit.fluxcd.io", "kustomize.toolkit.fluxcd.io", "image.toolkit.fluxcd.io"], resources: ["*"], verbs: ["get", "list", "update", "patch"]},
		] @contains()
	}] @contains()
}

"the takeover's access names the objects it stops, stamps and deletes": _from3x & test.#AddonRender & {
	expect: components: "fluxcd-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["fluxcd-helm-controller", "fluxcd-image-automation-controller", "fluxcd-image-reflector-controller", "fluxcd-kustomize-controller", "fluxcd-source-controller"], verbs: ["get", "delete"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["cluster-reconciler"], verbs: ["get", "patch"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin"], verbs: ["bind"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["flux-system:sa-helm-controller", "flux-system:sa-image-automation-controller", "flux-system:sa-image-reflector-controller", "flux-system:sa-kustomize-controller", "flux-system:sa-source-controller"], verbs: ["get", "delete"]},
		] @contains()
	}] @contains()
}

"fluxcd 3.x's components are orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "fluxcd-keep-3x"
		properties: rules: [{
			selector: componentNames: ["fluxcd-ns", "fluxcd-rbac", "fluxcd-CRD", "fluxcd-helm-controller", "fluxcd-source-controller", "fluxcd-kustomize-controller", "fluxcd-image-reflector-controller", "fluxcd-image-automation-controller"]
			propagation: "orphan"
		}]
	}] @contains()
}
