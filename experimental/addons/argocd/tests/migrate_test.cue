import "vela/test"

// An upgrade from 0.1.0 that takes over its objects, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "0.1.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"argocd-migrate-access"?: _|_
			"argocd-migrations"?:     _|_
			"argocd-migrate"?:        _|_
			argocd: properties: release: name: "argocd"
		}
		application: spec: {
			components: [{name: =~"^argocd-migrate"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
			policies: [{name: =~"^argocd-(migrate|install$)"}] @contains() @not()
		}
	}
}

"an upgrade within 1.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: {
			"argocd-migrate-access"?: _|_
			"argocd-migrations"?:     _|_
		}
		application: spec: {
			components: [{name: =~"^argocd-migrate-(pre|post)-"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade from 0.1.0 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	expect: error: =~"upgrading from argocd 0.1.0, which applied Argo CD's manifests itself: the chart can't install over them.*Set migration.enabled=true"
}

"an upgrade from 0.1.0 with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	parameter: chartInstall: false
	expect: {
		components: "argocd-migrations"?: _|_
		application: spec: workflow: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from 0.1.0 runs the takeover before the chart and the clean-up after it": _from0x & test.#AddonRender & {
	expect: {
		components: "argocd-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-0x":       =~"kind: detect"
				"installed-by-0x": =~"kind: guard"
				"takeover-0x":     =~"kind: migration"
				"recreate-0x":     =~"\\nafter: takeover-0x\\n"
				"clean-up-0x":     =~"\\nphase: post\\n"
			}
		}]
		application: spec: workflow: {
			steps: [
				{name: "migrate-pre", properties: policies: ["deploy-argocd", "argocd-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-argocd", "argocd-install"]},
				{name: "migrate-post", properties: policies: ["deploy-argocd", "argocd-migrate-post"]},
			] @contains()
		}
	}
}

"the takeover's access names the objects it stamps, recreates and deletes": _from0x & test.#AddonRender & {
	expect: components: "argocd-migrate-access": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["argocd-cm", "argocd-cmd-params-cm", "argocd-gpg-keys-cm", "argocd-rbac-cm", "argocd-ssh-known-hosts-cm", "argocd-tls-certs-cm"], verbs: ["get", "patch"]},
				{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["argocd-application-controller"], verbs: ["get", "delete"]},
				// Stamping a role or binding means holding what it grants: escalate and bind, on these names only.
				{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["argocd-application-controller"], verbs: ["get", "patch", "escalate", "bind"]},
			] @contains()
		}] @contains()
	}
}

"0.1.0's components are orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			name: "argocd-keep-0x"
			properties: rules: [{
				selector: componentNames: ["argocd-namespace", "argocd-resources", "appProject"]
				propagation: "orphan"
			}]
		}] @contains()
	}
}

// KubeVela's addon upgrade removes 0.1.0's unused definitions itself, so the clean-up leaves them to it.
"the clean-up touches no definitions and needs no access to them": _from0x & test.#AddonRender & {
	expect: components: {
		"argocd-migrations": properties: objects: [{kind: "ConfigMap", data: "clean-up-0x": !~"ComponentDefinition|definitions that no Application"}]
		"argocd-migrate-access": properties: objects: [{
			kind: "ClusterRole"
			rules: [...{apiGroups: [...!="core.oam.dev"]}]
		}] @contains()
	}
}
