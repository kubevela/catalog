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
	}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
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
		properties: {enable: true, rules: [{selector: componentNames: ["gadget-guard-access", =~"^guard-"]}, _] @exact()}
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
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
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

// The verify phase: the same Job and clean-up, after the deploy.

"the verify phase and its clean-up follow the deploy": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {
		name: "verify"
		type: "deploy"
		properties: policies: ["deploy-gadget", "gadget-verify"]
	}, {
		name: "verify-clean-up"
		type: "chartless-guard-install-check"
		properties: {
			check:     "remove"
			namespace: "gadget-system"
			objects: [
				{apiVersion: "batch/v1", kind: "Job", name: =~"^addon-chartless-guard-verify-[0-9a-f]{10}$", namespace: "vela-system"},
				{kind: "ServiceAccount", name: "gadget-verify", namespace: "vela-system"},
				{kind: "Role", name: "gadget-verify", namespace: "vela-system"},
				{kind: "RoleBinding", name: "gadget-verify", namespace: "vela-system"},
				{kind: "ClusterRole", name: "gadget-verify", namespace?: _|_},
				{kind: "ClusterRoleBinding", name: "gadget-verify", namespace?: _|_},
			] @exact()
		}
	}] @exact()
}

"the verify phase's Job runs the verify phase with its own account": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: =~"^verify-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["gadget-verify-access", "gadget-migrations"]
		properties: cmd: ["/migrate", "-addon", "gadget", "-phase", "verify", "-context", #"{"namespace":"gadget-system","installWith":"vela"}"#] @exact()
		traits: [{type: "service-account", properties: name: "gadget-verify"}, {type: "json-patch", properties: operations: [
			{path: "/spec/backoffLimit", value: 1000},
			{path: "/spec/template/spec/securityContext", value: runAsNonRoot: true},
			{path: "/spec/template/spec/containers/0/securityContext"},
			{path: "/metadata/finalizers", value: ["foregroundDeletion"]},
		]}]
	}] @contains()
}

"the verify phase's account lists nodes and reads its entries, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "gadget-verify-access": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "gadget-verify", namespace: "vela-system"}},
		{kind: "Role", rules: [{apiGroups: [""], resources: ["configmaps"], resourceNames: ["gadget-migrations"], verbs: ["get"]}] @exact()},
		{kind: "RoleBinding"},
		{kind: "ClusterRole", metadata: name: "gadget-verify", rules: [{apiGroups: [""], resources: ["nodes"], verbs: ["list"]}] @exact()},
		{kind: "ClusterRoleBinding"},
	] @exact()
}

"both checks deploy by their own overrides, and one apply-once policy keeps both removed": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [
		{type: "override", name: "gadget-guard"},
		{type: "override", name: "gadget-verify", properties: selector: ["gadget-verify-access", "gadget-migrations", =~"^verify-"] @exact()},
		{
			type: "apply-once"
			name: "gadget-guard-once"
			properties: rules: [
				{selector: componentNames: ["gadget-guard-access", =~"^guard-"]},
				{selector: componentNames: ["gadget-verify-access", =~"^verify-"], strategy: {path: ["*"], affect: "always"}},
			] @exact()
		},
	] @contains()
}

"the verify phase alone names the apply-once policy for itself": test.#AddonRender & {
	addon: ".."
	parameter: guard: false
	expect: {
		components: "gadget-guard-access"?: _|_
		application: spec: {
			workflow: steps: [{name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
			policies: [{type: "apply-once", name: "gadget-verify-once", properties: rules: [{selector: componentNames: ["gadget-verify-access", =~"^verify-"]}] @exact()}] @contains()
		}
	}
}

"verify off: no verify Job, access or steps": test.#AddonRender & {
	addon: ".."
	parameter: verify: false
	expect: {
		components: "gadget-verify-access"?: _|_
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}] @exact()
	}
}

"with the operator off there is nothing to verify either": test.#AddonRender & {
	addon: ".."
	parameter: installOperator: false
	expect: components: "gadget-verify-access"?: _|_
}

"migration.image names a mirror's copy of the runner for both checks": test.#AddonRender & {
	addon: ".."
	parameter: migration: image: "registry.example.com/addon-migrate:v1"
	expect: application: spec: components: [
		{name: =~"^guard-", properties: image: "registry.example.com/addon-migrate:v1"},
		{name: =~"^verify-", properties: image: "registry.example.com/addon-migrate:v1"},
	] @contains()
}
