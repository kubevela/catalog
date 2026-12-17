import "vela/test"

// An addon with no chart runs its guard as a chart addon does, from what it names in _migrate.install.

"the guard and its clean-up go first, named for the addon, in the namespace it names": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "guard"
		type: "deploy"
		properties: policies: ["deploy-gadget", "gadget-guard"]
	}, {
		name: "guard-clean-up"
		type: "chartless-guard-install-check"
		properties: {
			check:       "remove"
			installWith: "vela"
			namespace:   "gadget-system"
			charts: []
			policies: ["deploy-gadget"]
			objects: [
				{apiVersion: "batch/v1", kind: "Job", name: =~"^addon-chartless-guard-guard-[0-9a-f]{10}$", namespace: "vela-system"},
				{kind: "ServiceAccount", name: "gadget-guard", namespace: "vela-system"},
				{kind: "Role", name: "gadget-guard", namespace: "vela-system"},
				{kind: "RoleBinding", name: "gadget-guard", namespace: "vela-system"},
				{kind: "ClusterRole", name: "gadget-guard", namespace?: _|_},
				{kind: "ClusterRoleBinding", name: "gadget-guard", namespace?: _|_},
			] @exact()
		}
	}, {name: "deploy"}] @exact()
}

"the guard's Job reads the addon's namespace and context, with no chart to name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["gadget-guard-access", "gadget-migrations"]
		properties: cmd: ["/migrate", "-addon", "gadget", "-phase", "guard", "-context", #"{"namespace":"gadget-system","installWith":"vela","operator":"gadget-operator"}"#] @exact()
	}] @contains()
}

"the guard's account reads its entries and the operator, by name, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "gadget-guard-access": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "gadget-guard", namespace: "vela-system"}},
		{kind: "Role", rules: [{apiGroups: [""], resources: ["configmaps"], resourceNames: ["gadget-migrations"], verbs: ["get"]}] @exact()},
		{kind: "RoleBinding"},
		{kind: "ClusterRole", metadata: name: "gadget-guard", rules: [{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["gadget-operator"], verbs: ["get"]}] @exact()},
		{kind: "ClusterRoleBinding"},
	] @exact()
}

"applied once, and deployed by its own override": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "override"
		name: "gadget-guard"
		properties: selector: ["gadget-guard-access", "gadget-migrations", =~"^guard-"] @exact()
	}, {
		type: "apply-once"
		name: "gadget-guard-once"
		properties: {enable: true, rules: [{selector: componentNames: ["gadget-guard-access", =~"^guard-"]}] @exact()}
	}] @contains()
}

"with the operator off there is nothing to guard": test.#AddonRender & {
	addon: ".."
	parameter: installOperator: false
	expect: {
		components: "gadget-migrations"?:   _|_
		components: "gadget-guard-access"?: _|_
		application: spec: workflow: steps: [{name: "deploy"}] @exact()
	}
}

"an upgrade renders no record and no runner: an addon with no chart has no release to migrate": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.9.0"
	expect: {
		components: "gadget-migrate"?:        _|_
		components: "gadget-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}] @exact()
	}
}

"attaching migrations runs no runner either": test.#AddonRender & {
	addon: ".."
	parameter: migration: attach: ["mine"]
	expect: components: "gadget-migrate-access"?: _|_
}

"the CRDs Job comes first among the operator's components": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{name: "gadget-operator", dependsOn: [=~"^gadget-crds-[0-9a-f]{10}$"]}] @contains()
}
