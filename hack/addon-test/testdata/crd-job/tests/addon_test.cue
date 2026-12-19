import "vela/test"

// The Job applying the CRDs, as every installer renders it.
_job: {
	name: =~"^widget-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["widget-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		cmd: ["sh", "-c", =~"kubectl apply --server-side --force-conflicts --field-manager=\"\\$FIELD_MANAGER\" -f /tmp/crds/"]
	}
	traits: [{type: "service-account", properties: name: "widget-crds"}, {
		type: "json-patch"
		properties: {
			operations: [
				{path: "/spec/backoffLimit", value: 1000},
				{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
				{path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
				// Deleted with no propagation given, as an Application going may leave it, a Job takes its pods with it,
				// rather than leave one restarting for good once its ServiceAccount has gone.
				{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
			] @exact()
		}
	}] @exact()
}

_crdRule: {apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}

"the CRDs Job applies every manifest for the version, before the chart, which skips its crds/": test.#AddonRender & {
	addon: ".."
	expect: {
		components: widget: {
			type: "helmchart"
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "oci://registry.example.com/charts/widget", version: "1.3.0"}
				options: includeCRDs: false
				values: replicaCount: 1
			}
		}
		application: spec: {
			components: [_job & {
				properties: {
					env: [
						{name: "HOME", value: "/tmp"},
						{name: "CRDS", value: "https://widgets.example.com/releases/v1.3.0/crds/widgets.yaml https://widgets.example.com/releases/v1.3.0/crds/gadgets.yaml"},
						{name: "FIELD_MANAGER", value: "widget-addon"},
					] @exact()
				}
			}] @contains()
			policies: [{
				name: "widget-crds-clean-up"
				type: "garbage-collect"
				// The Job being replaced is an earlier version's, so by type, not name, or its pods are orphaned.
				properties: {
					rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}] @exact()
				}
			}] @contains()
		}
	}
}

"the CRDs Job downloads every manifest before it applies any": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [_job & {
			properties: cmd: [_, _, =~"(?s)set -eu.*for url in \\$CRDS.*curl -fsSL \"\\$url\".*done\nkubectl apply"]
		}] @contains()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "widget-crds-access": {
		type: "k8s-objects"
		properties: {
			objects: [{
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: "widget-crds", namespace: "vela-system"}
			}, {
				kind: "ClusterRole"
				metadata: name: "widget-crds"
				rules: [_crdRule] @exact()
			}, {
				kind: "ClusterRoleBinding"
				metadata: name: "widget-crds"
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "widget-crds"}
				subjects: [{kind: "ServiceAccount", name: "widget-crds", namespace: "vela-system"}]
			}] @exact()
		}
	}
}

"another version applies its own manifests": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.4.1"
	expect: application: spec: {
		components: [_job & {
			properties: env: [_, {name: "CRDS", value: =~"/v1\\.4\\.1/crds/widgets\\.yaml .*/v1\\.4\\.1/crds/gadgets\\.yaml$"}, _]
		}] @contains()
	}
}

"fieldManager names who owns what the Job applies": test.#AddonRender & {
	addon: ".."
	parameter: fieldManager: "widgets"
	expect: application: spec: {
		components: [_job & {
			properties: {
				env: [_, _, {name: "FIELD_MANAGER", value: "widgets"}] @exact()
			}
		}] @contains()
	}
}

"more script runs after the CRDs, with its own env and rules": test.#AddonRender & {
	addon: ".."
	parameter: extra: true
	expect: {
		application: spec: {
			components: [_job & {
				properties: {
					cmd: [_, _, =~"(?s)-f /tmp/crds/\nkubectl get crd widgets.example.com -o name >/tmp/seen$"]
					env: [{name: "HOME"}, {name: "CRDS"}, {name: "FIELD_MANAGER"}, {name: "EXTRA", value: "yes"}] @exact()
				}
			}] @contains()
		}
		components: "widget-crds-access": properties: objects: [_, {
			kind: "ClusterRole"
			rules: [_crdRule, {apiGroups: ["example.com"], resources: ["widgets"], verbs: ["list"]}] @exact()
		}, _]
	}
}

"flux: the HelmRelease skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: widget: {
			type: "k8s-objects"
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{kind: "HelmRepository"}, {
					kind: "HelmRelease"
					spec: {install: crds: "Skip", upgrade: crds: "Skip"}
				}] @exact()
			}
		}
		application: spec: {
			components: [_job] @contains()
		}
	}
}

"argo: the Application skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: widget: {
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{kind: "Application", spec: source: helm: skipCrds: true}] @exact()
			}
		}
		application: spec: {
			components: [_job] @contains()
		}
	}
}

"two charts: each skips its crds/ and waits for the Job, then for the charts it names": test.#AddonRender & {
	addon: ".."
	parameter: twoCharts: true
	expect: {
		components: widget: {
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$"] @exact()
			properties: options: includeCRDs: false
		}
		components: "widget-extras": {
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget"] @exact()
			properties: options: includeCRDs: false
		}
		application: spec: {
			components: [_job] @contains()
		}
	}
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^1.3.0"}
	expect: error: =~"version \\^1\\.3\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a range on the vela installer with the CRDs Job's reason first": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.3.0"
	expect: error:      =~"version ~1\\.3\\.0 is a range, and the CRDs Job applies one release's CRDs"
}

"refuses an exact version below minVersion before building any URL": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.1.0"
	expect: error:      =~"version 1\\.1\\.0 is older than 1\\.2\\.0"
}

"chartInstall false renders no Job, access or clean-up": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: spec: {
			components: [{type: "task"}] @contains() @not()
			policies: [{name: "widget-crds-clean-up"}] @contains() @not()
		}
		components: "widget-crds-access"?: _|_
		components: widget?:               _|_
	}
}

"chartsAfter: the chart waits for the addon's own component, which goes after it on disable": test.#AddonRender & {
	addon: ".."
	parameter: owner: true
	expect: {
		components: widget: {
			type: "helmchart"
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget-owner"] @exact()
		}
		components: "widget-owner": type: "k8s-objects"
		application: spec: {
			policies: [{
				name: "widget-keep-crds"
				type: "garbage-collect"
				properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["widget"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]
				} @exact()
			}] @contains()
		}
	}
}

"chartsAfter: a chart that waits for another waits for the component through it": test.#AddonRender & {
	addon: ".."
	parameter: {owner: true, twoCharts: true}
	expect: components: {
		widget: {
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget-owner"] @exact()
		}
		"widget-extras": {
			dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget"] @exact()
		}
	}
}

for w in ["flux", "argo"] {
	"chartsAfter on \(w): the installer's component waits for it, and goes first on disable": test.#AddonRender & {
		addon: ".."
		parameter: {owner: true, installWith: w}
		expect: {
			components: widget: {
				type: "k8s-objects"
				dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget-owner"] @exact()
			}
			application: spec: {
				policies: [{name: "widget-gc-order", type: "garbage-collect", properties: {order: "dependency"} @exact()}] @contains()
			}
		}
	}
}

for w in ["vela", "flux", "argo"] {
	"without chartsAfter on \(w), nothing waits beyond the CRDs and garbage collection keeps no order": test.#AddonRender & {
		addon: ".."
		parameter: installWith: w
		expect: {
			components: widget: {
				dependsOn: [=~"^widget-crds-[0-9a-f]{10}$"] @exact()
			}
			components: "widget-owner"?: _|_
			application: spec: {
				policies: [{type: "garbage-collect", properties: order: _}] @contains() @not()
			}
		}
	}
}

for w in ["flux", "argo"] {
	"two charts on \(w): a component per chart, each waiting for the Job, the first for chartsAfter too, the next for the first": test.#AddonRender & {
		addon: ".."
		parameter: {owner: true, twoCharts: true, installWith: w}
		expect: {
			components: widget: {
				type: "k8s-objects"
				dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget-owner"] @exact()
			}
			components: "widget-extras": {
				type: "k8s-objects"
				dependsOn: [=~"^widget-crds-[0-9a-f]{10}$", "widget"] @exact()
				properties: objects: [{metadata: name: "widget-extras"}] @exact()
			}
			application: spec: policies: [{name: "widget-gc-order", properties: {order: "dependency"} @exact()}] @contains()
		}
	}
}
