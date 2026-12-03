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

// A switch from the flux2 chart to the Flux Operator on a running install, as the docs give it.
_toOperator: {
	addon: ".."
	previousParameters: {}
	parameter: {operator: true, migration: enabled: true}
}

// The switch back, from the Flux Operator to the flux2 chart.
_toChart: {
	addon: ".."
	previousParameters: operator: true
	parameter: migration: enabled: true
}

// The objects the flux2 chart installs, which a switch hands over by name.
_chartNames: {
	deployments: ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher"]
	serviceaccounts: ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher-controller"]
	services: ["notification-controller", "source-controller", "source-watcher", "webhook-receiver"]
	networkpolicies: ["allow-egress", "allow-scraping", "allow-webhooks"]
	clusterroles: ["crd-controller", "flux-edit", "flux-view"]
	clusterrolebindings: ["cluster-reconciler", "crd-controller"]
	crds: [
		"alerts.notification.toolkit.fluxcd.io",
		"artifactgenerators.source.extensions.fluxcd.io",
		"buckets.source.toolkit.fluxcd.io",
		"externalartifacts.source.toolkit.fluxcd.io",
		"gitrepositories.source.toolkit.fluxcd.io",
		"helmcharts.source.toolkit.fluxcd.io",
		"helmreleases.helm.toolkit.fluxcd.io",
		"helmrepositories.source.toolkit.fluxcd.io",
		"imagepolicies.image.toolkit.fluxcd.io",
		"imagerepositories.image.toolkit.fluxcd.io",
		"imageupdateautomations.image.toolkit.fluxcd.io",
		"kustomizations.kustomize.toolkit.fluxcd.io",
		"ocirepositories.source.toolkit.fluxcd.io",
		"providers.notification.toolkit.fluxcd.io",
		"receivers.notification.toolkit.fluxcd.io",
	]
}

// No runner: no migrations ConfigMap, Jobs or workflow.
_noRunner: {
	components: "fluxcd-migrations"?: _|_
	application: spec: {
		components: [{name: =~"^fluxcd-migrate-(pre|post)-"}] @contains() @not()
		workflow: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"a fresh install on the operator route runs no migrations": test.#AddonRender & {
	addon: ".."
	parameter: operator: true
	expect: _noRunner
}

"an upgrade within 4.x on the operator route runs no migrations, and its upgrade rules don't read the operator": test.#AddonRender & {
	addon:           ".."
	previousVersion: "4.0.0"
	previousParameters: operator: true
	parameter: {operator: true, monitoring: true}
	expect: _noRunner
}

"a parameter change on the chart route runs no migrations": test.#AddonRender & {
	addon: ".."
	previousParameters: monitoring: true
	expect: _noRunner
}

"a parameter change on the operator route runs no migrations": test.#AddonRender & {
	addon: ".."
	previousParameters: operator: true
	parameter: {operator: true, fluxVersion: "2.10.x"}
	expect: _noRunner
}

"switching to the operator without migration.enabled is refused, naming it": test.#AddonRender & {
	addon: ".."
	previousParameters: {}
	parameter: operator: true
	expect: error: =~"switching a running Flux from the flux2 chart to the Flux Operator.*Set migration.enabled=true"
}

"switching back to the chart without migration.enabled is refused, naming it": test.#AddonRender & {
	addon: ".."
	previousParameters: operator: true
	expect: error: =~"switching a running Flux from the Flux Operator to the flux2 chart.*Set migration.enabled=true"
}

"switching with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon: ".."
	previousParameters: {}
	parameter: {operator: true, chartInstall: false}
	expect: _noRunner
}

"an upgrade from 3.x straight onto the operator is refused, naming the chart route's takeover": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.3"
	parameter: {operator: true, migration: enabled: true}
	expect: error: =~"upgrading from fluxcd 3.x onto the Flux Operator.*operator=false and migration.enabled=true"
}

"switching to the operator after the upgrade from 3.x is not refused": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.3"
	previousParameters: migration: enabled: true
	parameter: {operator: true, migration: enabled: true}
	expect: components: "fluxcd-instance": dependsOn: ["fluxcd"]
}

"the switches are migrations keyed on the charts' majors, flux2 2.x and flux-operator 0.x": _toOperator & test.#AddonRender & {
	expect: components: "fluxcd-migrations": properties: objects: [{
		data: {
			"current-route":         =~"kind: detect"
			"installed-by-chart":    =~"(?s)kind: guard.*from: \\{major: 2\\}\\nto: \\{major: 0\\}"
			"keep-chart-objects":    =~"(?s)kind: migration.*from: \\{major: 2\\}\\nto: \\{major: 0\\}"
			"release-chart-objects": =~"(?s)kind: migration\\nphase: post.*from: \\{major: 2\\}\\nto: \\{major: 0\\}"
			"installed-by-operator": =~"(?s)kind: guard.*from: \\{major: 0\\}\\nto: \\{major: 2\\}"
			"stop-operator":         =~"(?s)kind: migration.*from: \\{major: 0\\}\\nto: \\{major: 2\\}"
			"takeover-operator":     =~"(?s)kind: migration.*from: \\{major: 0\\}\\nto: \\{major: 2\\}\\nafter: stop-operator"
		}
	}]
}

"switching to the operator runs the switch around the operator chart and the FluxInstance": _toOperator & test.#AddonRender & {
	expect: {
		application: spec: {
			workflow: steps: [
				{name: "migrate-pre", properties: policies: ["deploy-fluxcd", "fluxcd-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-fluxcd", "fluxcd-install"]},
				{name: "migrate-post", properties: policies: ["deploy-fluxcd", "fluxcd-migrate-post"]},
			] @contains()
			policies: [{
				name: "fluxcd-install"
				type: "override"
				properties: selector: ["fluxcd", "fluxcd-instance", "fluxcd-migrate"]
			}] @contains()
			// The pre Job targets the operator's chart, which the runner gates the switch's entries on.
			components: [{
				name: =~"^fluxcd-migrate-pre-[0-9a-f]{10}$"
				properties: cmd: ["/migrate", "-addon", "fluxcd", "-phase", "pre", "-target", "0.64.0", "-repo", "oci://ghcr.io/controlplaneio-fluxcd/charts", "-chart", "flux-operator", ...]
			}] @contains()
		}
		components: "fluxcd-instance": dependsOn: ["fluxcd"]
	}
}

"switching to the operator keeps the chart's objects from KubeVela's clean-up, for the FluxInstance to take over": _toOperator & test.#AddonRender & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "fluxcd-hand-over"
		properties: rules: [{
			selector: {
				componentNames: ["fluxcd"]
				// Each name once, in the order _chartNames lists them.
				resourceNames: [
					for n in _chartNames.deployments {n},
					"source-watcher-controller", "webhook-receiver",
					for n in _chartNames.networkpolicies {n},
					for n in _chartNames.clusterroles {n},
					"cluster-reconciler",
					for n in _chartNames.crds {n},
				]
			}
			propagation: "orphan"
		}]
	}] @contains()
}

"switching back to the chart runs the switch around the flux2 chart": _toChart & test.#AddonRender & {
	expect: {
		components: "fluxcd-instance"?: _|_
		application: spec: {
			policies: [{
				name: "fluxcd-install"
				type: "override"
				properties: selector: ["fluxcd", "fluxcd-migrate"]
			}] @contains()
			components: [{
				name: =~"^fluxcd-migrate-pre-[0-9a-f]{10}$"
				properties: cmd: ["/migrate", "-addon", "fluxcd", "-phase", "pre", "-target", "2.20.0", "-repo", "https://fluxcd-community.github.io/helm-charts", "-chart", "flux2", ...]
			}] @contains()
		}
	}
}

"a switch's access names the FluxInstance and the chart's objects it marks, stamps and deletes": _toOperator & test.#AddonRender & {
	expect: components: "fluxcd-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["fluxcd-helm-release"], verbs: ["get"]},
			{apiGroups: ["fluxcd.controlplane.io"], resources: ["fluxinstances"], resourceNames: ["flux"], verbs: ["get", "patch", "delete"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: _chartNames.deployments, verbs: ["get", "patch", "delete"]},
			{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: _chartNames.serviceaccounts, verbs: ["get", "patch", "delete"]},
			{apiGroups: [""], resources: ["services"], resourceNames: _chartNames.services, verbs: ["get", "patch", "delete"]},
			{apiGroups: ["networking.k8s.io"], resources: ["networkpolicies"], resourceNames: _chartNames.networkpolicies, verbs: ["get", "patch", "delete"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: _chartNames.clusterroles, verbs: ["get", "patch", "delete", "escalate"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: _chartNames.clusterrolebindings, verbs: ["get", "patch", "delete"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin", "crd-controller"], verbs: ["bind"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _chartNames.crds, verbs: ["get", "patch", "delete"]},
		] @contains()
	}] @contains()
}

"the switch back has the same access": _toChart & test.#AddonRender & {
	expect: components: "fluxcd-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["fluxcd.controlplane.io"], resources: ["fluxinstances"], resourceNames: ["flux"], verbs: ["get", "patch", "delete"]},
		] @contains()
	}] @contains()
}

"a renamed release moves the route's ConfigMap the detect reads": _toOperator & test.#AddonRender & {
	parameter: releaseName: "flux"
	expect: components: "fluxcd-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: [""], resources: ["configmaps"], resourceNames: ["flux-helm-release"], verbs: ["get"]}] @contains()
	}] @contains()
}

"switching back to the chart keeps nothing from KubeVela's clean-up": _toChart & test.#AddonRender & {
	expect: application: spec: policies: [{name: "fluxcd-hand-over"}] @contains() @not()
}

"an upgrade from 3.x with installWith argo is refused: the takeover runs on the vela installer": test.#AddonRender & {
	_from3x
	parameter: installWith: "argo"
	expect: error: =~"upgrading from fluxcd 3.x with installWith argo: the takeover of 3.x's objects runs on the vela installer only. Upgrade with installWith vela and migration.enabled=true first, then switch to argo"
}

"switching route with installWith argo is refused: the switch runs on the vela installer": test.#AddonRender & {
	_toOperator
	parameter: installWith: "argo"
	expect: error: =~"switching Flux between the flux2 chart and the Flux Operator with installWith argo: the switch hands Flux's objects over through Helm releases the vela installer keeps. Switch with installWith vela, then move to argo"
}

"switching back to the chart with installWith argo is refused too": test.#AddonRender & {
	_toChart
	parameter: installWith: "argo"
	expect: error: =~"switching Flux between the flux2 chart and the Flux Operator with installWith argo"
}

"a parameter change with installWith argo, on the same route, is not refused": test.#AddonRender & {
	addon: ".."
	previousParameters: installWith: "argo"
	parameter: {installWith: "argo", monitoring: true}
	expect: components: fluxcd: properties: objects: [{kind: "Application"}]
}
