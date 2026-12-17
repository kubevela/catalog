import (
	"strings"
	"vela/test"
)

// Agent Router (formerly Envoy AI Gateway), installed beside Envoy Gateway with aiGateway.

_crds: ["aigatewayroutes", "aiservicebackends", "backendsecuritypolicies", "gatewayconfigs", "mcproutes", "quotapolicies"]

// _crdURLs are Agent Router's CRD files at a release, from the project's repository or a mirror of it.
_crdURLs: {
	#base:    *"https://raw.githubusercontent.com/theagentrouter/agent-router" | string
	#version: *"1.3.0" | string
	out: [for c in _crds {"\(#base)/v\(#version)/manifests/charts/ai-gateway-crds-helm/templates/aigateway.envoyproxy.io_\(c).yaml"}]
}

// The Envoy Gateway configuration Agent Router needs: the Backend API, and its controller hooked into xDS translation.
_hooked: {
	#namespace: *"envoy-gateway-system" | string
	config: envoyGateway: {
		extensionApis: {enableBackend: true, enableEnvoyPatchPolicy: true}
		extensionManager: {
			hooks: xdsTranslator: {
				translation: {listener: includeAll: true, route: includeAll: true, cluster: includeAll: true, secret: includeAll: true}
				post: ["Translation", "Cluster", "Route"]
			}
			service: fqdn: {hostname: "ai-gateway-controller.\(#namespace).svc.cluster.local", port: 1063}
		}
	}
}

_agentRouterCrate: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-agent-router"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "agent-router-v1alpha1-backend"
				spec: {crate: "agent-router", apiVersion: "v1alpha1"}
			}, {
				kind: "ComponentDefinition"
				metadata: name: "agent-router-v1alpha1-ai-route"
				spec: {crate: "agent-router", apiVersion: "v1alpha1"}
			}, {
				kind: "ComponentDefinition"
				metadata: name: "agent-router-v1alpha1-mcp-route"
				spec: {crate: "agent-router", apiVersion: "v1alpha1"}
			}] @contains()
		}
	}]
}]

"Agent Router is off by default: no chart, no definitions, no hooks, and Envoy Gateway's CRDs alone": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "agent-router"?: _|_
		// The crate's Application stays, holding no definitions, so a later upgrade can tell what it installed.
		components: "crate-agent-router": properties: objects: [{metadata: annotations: "crates.oam.dev/lines": "{\"v1alpha1\":false}", spec: components: []}]
		components: "envoy-gateway": properties: values: config?: _|_
		application: spec: {
			components: [{type: "task", properties: env: [_, {name: "CRDS", value: "https://github.com/envoyproxy/gateway/releases/download/v1.10.0/envoy-gateway-crds.yaml"}, ...]}] @contains()
		}
		plan: {
			scenarios: "ai-gateway": false
			crates: "agent-router": lines: v1alpha1: false
		}
	}
}

"aiGateway installs Agent Router's chart after Envoy Gateway's, hooks Envoy Gateway to it, and ships the agent-router definitions": test.#AddonRender & {
	addon: ".."
	parameter: aiGateway: true
	expect: {
		components: "agent-router": {
			type: "helmchart"
			dependsOn: [=~"^envoy-gateway-crds-[0-9a-f]{10}$", "envoy-gateway"]
			properties: {
				chart: {source: "oci://docker.io/envoyproxy/ai-gateway-helm", version: "1.3.0"}
				release: {name: "agent-router", namespace: "envoy-gateway-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "ai-gateway-controller"}, condition: type: "Available"}]
				values: {
					envoyGateway: namespace: "envoy-gateway-system"
					controller: {
						replicaCount:         1
						podDisruptionBudget?: _|_
						mutatingWebhook?:     _|_
						mcp?:                 _|_
						fileIDEncryption?:    _|_
						image?:               _|_
					}
					global?: _|_
				}
			}
		}
		components: "envoy-gateway": properties: values: _hooked & {config: envoyGateway: extensionManager: backendResources?: _|_}
		components: "crate-agent-router": _agentRouterCrate
		// The CRDs Job applies Agent Router's CRDs from its release beside Envoy Gateway's.
		application: spec: {
			components: [{
				type: "task"
				properties: env: [_, {name: "CRDS", value: "https://github.com/envoyproxy/gateway/releases/download/v1.10.0/envoy-gateway-crds.yaml " + strings.Join(_crdURLs.out, " ")}, ...]
			}] @contains()
		}
		plan: {
			scenarios: {"ai-gateway": true, "ai-gateway-argo": false}
			crates: "agent-router": lines: v1alpha1: true
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
		// The seeds are the chart's own, kept by Helm's lookup, on every installer but Argo CD.
		components: "agent-router-seeds"?: _|_
	}
}

"aiGatewayVersion picks the chart and the release the CRDs come from, a leading v taken": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayVersion: "v1.2.1", version: "1.9.4"}
	expect: {
		components: "agent-router": properties: chart: version: "1.2.1"
		application: spec: {
			components: [{type: "task", properties: env: [_, {name: "CRDS", value: =~(_crdURLs & {#version: "1.2.1"}).out[0]}, ...]}] @contains()
		}
	}
}

"aiGatewayCRDsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayCRDsURL: "https://mirror.example.com/agent-router/"}
	expect: application: spec: {
		components: [{
			type: "task"
			properties: env: [_, {name: "CRDS", value: =~strings.Join((_crdURLs & {#base: "https://mirror.example.com/agent-router"}).out, " ")}, ...]
		}] @contains()
	}
}

"refuses an Agent Router range, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayVersion: "^1.3.0"}
	expect: error: =~"aiGatewayVersion \\^1.3.0 is not an exact version, such as 1.3.0"
}

"refuses Agent Router older than 1.2.0": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayVersion: "1.1.0"}
	expect: error: =~"aiGatewayVersion 1.1.0 is older than 1.2.0, the oldest this addon supports"
}

"refuses Agent Router 1.3 on Envoy Gateway older than 1.10.0": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, version: "1.9.4"}
	expect: error: =~"Agent Router 1.3.0 needs Envoy Gateway 1.10.0 or later, and version is 1.9.4"
}

"Agent Router 1.2 runs on Envoy Gateway 1.9.2 or later": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayVersion: "1.2.1", version: "1.9.2"}
	expect: components: "agent-router": properties: chart: version: "1.2.1"
}

"refuses Agent Router 1.2 on Envoy Gateway older than 1.9.2": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, aiGatewayVersion: "1.2.1", version: "1.9.1"}
	expect: error: =~"Agent Router 1.2.1 needs Envoy Gateway 1.9.2 or later, and version is 1.9.1"
}

"inferencePools lets Envoy Gateway route to InferencePools": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, inferencePools: true}
	expect: components: "envoy-gateway": properties: values: config: envoyGateway: extensionManager: {
		backendResources: [{group: "inference.networking.k8s.io", kind: "InferencePool", version: "v1"}] @exact()
	}
}

"namespace moves Agent Router's controller, and the hook and the InferencePool access follow it": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, namespace: "gateways"}
	expect: {
		components: "agent-router": properties: {
			release: namespace: "gateways"
			values: envoyGateway: namespace: "gateways"
		}
		components: "envoy-gateway": properties: values: _hooked & {#namespace: "gateways"}
	}
}

"replicas and highAvailability reach Agent Router's controller too": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, replicas: 2, highAvailability: true}
	expect: components: "agent-router": properties: values: controller: {replicaCount: 2, podDisruptionBudget: enabled: true}
}

"pod settings reach Agent Router's controller, all but resources": test.#AddonRender & {
	addon: ".."
	parameter: {
		aiGateway: true
		resources: requests: cpu: "200m"
		nodeSelector: pool: "edge"
		tolerations: [{key: "edge", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "agent-router": properties: values: controller: {
		nodeSelector: pool: "edge"
		tolerations: [{key: "edge", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		priorityClassName: "system-cluster-critical"
		resources?:        _|_
	}
}

"imageRegistry and imagePullSecrets reach Agent Router's controller and its external processor": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "agent-router": properties: values: {
		controller: image: repository: "registry.example.com/envoyproxy/ai-gateway-controller"
		extProc: image: repository:    "registry.example.com/envoyproxy/ai-gateway-extproc"
		global: imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values win, keyed by chart": test.#AddonRender & {
	addon: ".."
	parameter: {
		aiGateway: true
		values: {
			"agent-router": controller: replicaCount: 3
			"envoy-gateway": config: envoyGateway: extensionManager: service: fqdn: port: 1064
		}
	}
	expect: {
		components: "agent-router": properties: values: controller: replicaCount: 3
		components: "envoy-gateway": properties: values: config: envoyGateway: extensionManager: service: fqdn: port: 1064
	}
}

"flux: a HelmRelease for Agent Router that waits for Envoy Gateway's": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, installWith: "flux"}
	expect: components: "envoy-gateway": properties: {
		objects: [{kind: "HelmRepository"}, {
			kind: "HelmRelease"
			metadata: name: "envoy-gateway"
			spec: values:   _hooked
		}] @exact()
	}
	expect: components: "agent-router": {
		dependsOn: [=~"^envoy-gateway-crds-[0-9a-f]{10}$", "envoy-gateway"] @exact()
		properties: objects: [{
			kind: "HelmRelease"
			metadata: name: "agent-router"
			spec: {
				chart: spec: {chart: "ai-gateway-helm", version: "1.3.0", sourceRef: name: "envoy-gateway"}
				dependsOn: [{name: "envoy-gateway", namespace: "vela-system"}]
				targetNamespace: "envoy-gateway-system"
				values: controller: mutatingWebhook?: _|_
			}
		}] @exact()
	}
	// Agent Router goes before Envoy Gateway on disable.
	expect: application: spec: policies: [{name: "envoy-gateway-gc-order", properties: order: "dependency"}] @contains()
}

// Argo CD renders charts without Helm's lookup, so the chart would make a new webhook CA and new seeds at every sync.
"argo: cert-manager issues the webhook's certificate and the seeds come from Secrets the addon makes once": test.#AddonRender & {
	addon: ".."
	parameter: {aiGateway: true, installWith: "argo"}
	expect: {
		components: "agent-router": properties: objects: [{
			kind: "Application"
			metadata: name: "agent-router"
			spec: source: helm: values: =~"certManager:\n      enable: true\n" & =~"existingSecret: agent-router-file-id-seed\n" & =~"existingSecret: agent-router-mcp-session-seed\n"
		}]
		components: "agent-router-seeds-access": {
			type: "k8s-objects"
			dependsOn: ["envoy-gateway"]
			properties: {
				objects: [{
					kind: "ServiceAccount"
					metadata: {name: "agent-router-seeds", namespace: "vela-system"}
				}, {
					kind: "Role"
					metadata: {name: "agent-router-seeds", namespace: "envoy-gateway-system"}
					rules: [
						{apiGroups: [""], resources: ["secrets"], resourceNames: ["agent-router-file-id-seed", "agent-router-mcp-session-seed"], verbs: ["get"]},
						{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
					] @exact()
				}, {
					kind: "RoleBinding"
					metadata: {name: "agent-router-seeds", namespace: "envoy-gateway-system"}
					subjects: [{kind: "ServiceAccount", name: "agent-router-seeds", namespace: "vela-system"}]
				}] @exact()
			}
		}
		application: spec: {
			components: [{
				name: =~"^agent-router-seeds-[0-9a-f]{10}$"
				type: "task"
				dependsOn: ["agent-router-seeds-access"]
				properties: {
					image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
					env: [{name: "HOME"}, {name: "NAMESPACE", value: "envoy-gateway-system"}, {name: "SECRETS", value: "agent-router-file-id-seed agent-router-mcp-session-seed"}]
					// The seed is written to a file and never passes through KubeVela.
					cmd: [_, _, =~"--from-file=seed=" & !~"--from-literal"]
				}
			}] @contains()
		}
		plan: {
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
		plan: scenarios: "ai-gateway-argo": true
	}
}

"chartInstall false with aiGateway ships the agent-router definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, aiGateway: true}
	expect: {
		components: "crate-agent-router":         _agentRouterCrate
		components: "agent-router"?:              _|_
		components: "agent-router-seeds-access"?: _|_
	}
}

"ships the agent-router-credentials config template, for a provider's credentials in an app's namespace": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: "config-template-agent-router-credentials": {
		metadata: {
			labels: "config.oam.dev/scope":          "project"
			annotations: "config.oam.dev/sensitive": "true"
		}
		data: schema: =~"apiKey" & =~"awsSecretAccessKey" & =~"azureClientSecret" & =~"gcpServiceAccountKey"
	}
}
