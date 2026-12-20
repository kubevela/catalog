import "vela/test"

// The Job, as an addon with no chart renders it.
_job: {
	name: =~"^gadget-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["gadget-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
	}
	traits: [{type: "service-account", properties: name: "gadget-crds"}, {type: "json-patch"}] @exact()
}

_crdRule: {apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}

"with no chart, the Job runs the addon's script alone, with no manifests to download": test.#AddonRender & {
	addon: ".."
	expect: {
		application: spec: {
			components: [{name: "gadget-crds-access"}, _job & {
				properties: {
					cmd: ["sh", "-c", =~"(?s)^set -eu\ncurl -fsSL \"https://gadgets\\.example\\.com/releases/v\\$VERSION/install\\.yaml\""]
					env: [
						{name: "HOME", value: "/tmp"},
						{name: "FIELD_MANAGER", value: "gadget-addon"},
						{name: "VERSION", value: "2.0.0"},
					] @exact()
				}
			}] @exact()
			policies: [{
				name: "gadget-crds-clean-up"
				type: "garbage-collect"
				properties: {
					rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}] @exact()
				}
			}] @exact()
		}
	}
}

"with no chart, the script downloads nothing the Job would apply whole": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [_, _job & {
		properties: cmd: [_, _, !~"for url in \\$CRDS"]
	}]
}

"with no chart, the Job's account may touch CustomResourceDefinitions and what the script names": test.#AddonRender & {
	addon: ".."
	expect: components: "gadget-crds-access": {
		type: "k8s-objects"
		properties: {
			objects: [{
				kind: "ServiceAccount"
				metadata: {name: "gadget-crds", namespace: "vela-system"}
			}, {
				kind: "ClusterRole"
				metadata: name: "gadget-crds"
				rules: [_crdRule, {apiGroups: ["gadgets.example.com"], resources: ["gadgets"], verbs: ["list"]}] @exact()
			}, {
				kind: "ClusterRoleBinding"
				subjects: [{kind: "ServiceAccount", name: "gadget-crds", namespace: "vela-system"}]
			}] @exact()
		}
	}
}

"with no chart, urls download and apply first, then the script runs": test.#AddonRender & {
	addon: ".."
	parameter: byURL: true
	expect: application: spec: components: [_, _job & {
		properties: {
			cmd: [_, _, =~"(?s)for url in \\$CRDS.*-f /tmp/crds/\ncurl -fsSL \"https://gadgets"]
			env: [
				{name: "HOME"},
				{name: "CRDS", value: "https://gadgets.example.com/releases/v2.0.0/crds.yaml"},
				{name: "FIELD_MANAGER"},
				{name: "VERSION"},
			] @exact()
		}
	}]
}

"with no chart, urls alone apply as a chart's do": test.#AddonRender & {
	addon: ".."
	parameter: {byURL: true, script: false}
	expect: application: spec: components: [_, _job & {
		properties: {
			cmd: [_, _, =~"(?s)set -eu.*for url in \\$CRDS.*kubectl apply --server-side --force-conflicts --field-manager=\"\\$FIELD_MANAGER\" -f /tmp/crds/$"]
			env: [{name: "HOME"}, {name: "CRDS"}, {name: "FIELD_MANAGER"}] @exact()
		}
	}]
}

"with no chart, fieldManager names who owns what the Job applies": test.#AddonRender & {
	addon: ".."
	parameter: fieldManager: "gadgets"
	expect: application: spec: components: [_, _job & {
		properties: {
			env: [_, {name: "FIELD_MANAGER", value: "gadgets"}, _] @exact()
		}
	}]
}

"another version is another Job": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.1.0"
	expect: application: spec: components: [_, _job & {
		properties: {
			env: [_, _, {name: "VERSION", value: "2.1.0"}] @exact()
		}
	}]
}

"refuses a Job with neither urls nor a script, which would apply nothing": test.#AddonRender & {
	addon: ".."
	parameter: script: false
	expect: error:     =~"the CRDs Job needs urls to apply, or a script that applies them"
}

"an addon that leaves the Job out renders none of it": test.#AddonRender & {
	addon: ".."
	parameter: none: true
	expect: application: spec: {
		components: [] @exact()
		policies?: [] @exact()
	}
}

// The task definition names the Job <app>-<component>, and Kubernetes labels its pods with that name, at most 63
// characters. Here the app is addon-crd-job-alone, so a prefix of 27 characters makes 63.
_patches: [{path: "/spec/backoffLimit"}, {path: "/spec/template/spec/securityContext"}, {path: "/spec/template/spec/containers/0/securityContext"}, {path: "/spec/template/spec/volumes"}, {path: "/spec/template/spec/containers/0/volumeMounts"}, {path: "/metadata/finalizers"}]

"a Job whose name fits keeps the name the task definition gives it": test.#AddonRender & {
	addon: ".."
	parameter: prefix: "gadget-controller-abcdefghi"
	expect: application: spec: components: [_, {
		name: =~"^gadget-controller-abcdefghi-crds-[0-9a-f]{10}$"
		traits: [_, {type: "json-patch", properties: operations: _patches @exact()}]
	}]
}

"a Job whose name would overrun a label is named for its component alone": test.#AddonRender & {
	addon: ".."
	parameter: prefix: "gadget-controller-abcdefghij"
	expect: application: spec: components: [_, {
		name: =~"^gadget-controller-abcdefghij-crds-[0-9a-f]{10}$"
		traits: [_, {type: "json-patch", properties: operations: [
			for p in _patches {p},
			{op: "replace", path: "/metadata/name", value: =~"^gadget-controller-abcdefghij-crds-[0-9a-f]{10}$"},
		] @exact()}]
	}]
}

"a Job whose component name alone would overrun a label is cut to 63 characters, hash kept": test.#AddonRender & {
	addon: ".."
	parameter: prefix: "gadget-controller-for-the-very-long-named-widget-kind"
	expect: application: spec: components: [_, {
		name: =~"^gadget-controller-for-the-very-long-named-widget-kind-crds-[0-9a-f]{10}$"
		traits: [_, {type: "json-patch", properties: operations: [
			for p in _patches {p},
			{op: "replace", path: "/metadata/name", value: =~"^gadget-controller-for-the-very-long-named-widge-crds-[0-9a-f]{10}$"},
		] @exact()}]
	}]
}
