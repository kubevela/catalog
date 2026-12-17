import "vela/test"

// The platform's sinks most cases use.
_loki: {name: "platform-loki", type: "loki", endpoint: "http://loki.o11y:3100"}
_archive: {name: "archive", type: "s3", bucket: "acme-logs", region: "eu-west-1", credentials: {accessKeyId: "archive-key-id", secretAccessKey: "archive-secret"}}

"installs the node agent from Vector's chart into the vector namespace": test.#AddonRender & {
	addon: ".."
	expect: components: vector: {
		type: "helmchart"
		properties: {
			chart: {source: "vector", repoURL: "https://helm.vector.dev", version: "0.63.0"}
			release: {name: "vector", namespace: "vector"}
			values: {
				role: "Agent"
				// The gate's routes are a second config directory, watched.
				args: ["--config-dir", "/etc/vector/", "--config-dir", "/etc/vector-routes/", "--watch-config"]
				service: enabled:         false
				serviceHeadless: enabled: false
				// The agent's own logs are never collected, so nothing it prints can loop back to it.
				podLabels: "vector.dev/collect": "false"
				customConfig: {
					sources: k8s: {
						type:                           "kubernetes_logs"
						extra_namespace_label_selector: "vector.dev/collector!=dedicated"
						extra_label_selector:           "vector.dev/collect!=false"
						// A new pod's logs, and a new agent's, are read within 5 seconds, not Vector's minute.
						glob_minimum_cooldown_ms: 5000
					}
					// Pipelines are app_*, which must match something.
					transforms: app__none: {type: "filter", inputs: ["k8s"], condition: "false"}
					// With no platform sinks there is no relay, and pipelines go nowhere.
					sinks: {
						none: {type: "blackhole", inputs: ["k8s", "app_*"]}
						to_relay?: _|_
					}
				}
			}
		}
	}
}

"runs the gate and the ConfigMap sidecar beside the agent": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [_loki]
	expect: components: vector: properties: values: extraContainers: [{
		name:  "configmaps"
		image: =~"^kiwigrid/k8s-sidecar:2.14.3"
		env: [
			{name: "LABEL", value: "vector.addons.oam.dev/kind"},
			{name: "FOLDER", value: "/staging"},
			{name: "RESOURCE", value: "configmap"},
			{name: "NAMESPACE", value: "ALL"},
			{name: "UNIQUE_FILENAMES", value: "true"},
		]
	}, {
		name:  "gate"
		image: "timberio/vector:0.63.0-debian"
		command: ["/gate/gate.sh"]
		env: [
			{name: "STAGING", value: "/staging"},
			{name: "LIVE", value: "/etc/vector-routes"},
			{name: "BASE", value: "/etc/vector/vector.yaml"},
			{name: "PLATFORM_SINKS", value: "platform-loki"},
		]
	}]
}

"ships the gate script the agent runs, in its release": test.#AddonRender & {
	addon: ".."
	expect: components: vector: properties: values: {
		extraObjects: [{
			kind: "ConfigMap"
			metadata: {name: "vector-gate", namespace: "vector"}
			data: "gate.sh": =~"^#!/bin/sh\n# The gate: builds the Vector config for each namespace"
		}, ...] @contains()
	}
}

"the agent sends pipelines to the relay, which holds the platform's sinks and their credentials": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [_loki, _archive]
	expect: components: {
		vector: properties: values: {
			customConfig: sinks: {
				none: inputs: ["k8s"]
				to_relay: {type: "vector", inputs: ["app_*"], address: "http://vector-relay.vector.svc:6000"}
			}
			// The agent holds no credentials, so a team's VRL has none to read.
			env?: _|_
		}
		"vector-relay": {
			type: "helmchart"
			properties: {
				// Every release is of Vector's one chart.
				chart: {source: "vector", repoURL: "https://helm.vector.dev", version: "0.63.0"}
				release: {name: "vector-relay", namespace: "vector"}
				values: {
					role:     "Stateless-Aggregator"
					replicas: 2
					podLabels: "vector.dev/collect": "false"
					// Vector reads its sinks' credentials from files: it leaves ${VAR} in a config unexpanded.
					env?: _|_
					extraVolumes: [{name: "sink-credentials", projected: sources: [{secret: {name: "vector-sink-credentials", items: [
						{key: "archive-key-id", path: "VECTOR_SINK_ARCHIVE_ACCESS_KEY_ID"},
						{key: "archive-secret", path: "VECTOR_SINK_ARCHIVE_SECRET_ACCESS_KEY"},
					]}}]}]
					extraVolumeMounts: [{name: "sink-credentials", mountPath: "/etc/vector-credentials", readOnly: true}]
					customConfig: {
						secret: credentials: {type: "directory", path: "/etc/vector-credentials"}
						sources: vector_in: {type: "vector", address: "0.0.0.0:6000"}
						transforms: vector_pick: {
							type: "route"
							inputs: ["vector_in"]
							route: {
								"platform-loki": "includes(array(.vector_platform_sinks) ?? [], \"platform-loki\")"
								archive:         "includes(array(.vector_platform_sinks) ?? [], \"archive\")"
							}
						}
						sinks: {
							"platform-loki": {type: "loki", inputs: ["vector_pick.platform-loki"], endpoint: "http://loki.o11y:3100", labels: vector_namespace: "{{ \"{{\" }} vector_namespace }}"}
							archive: {
								type: "aws_s3"
								inputs: ["vector_pick.archive"]
								bucket: "acme-logs"
								region: "eu-west-1"
								auth: {access_key_id: "SECRET[credentials.VECTOR_SINK_ARCHIVE_ACCESS_KEY_ID]", secret_access_key: "SECRET[credentials.VECTOR_SINK_ARCHIVE_SECRET_ACCESS_KEY]"}
							}
						}
					}
				}
			}
		}
	}
}

"limits each namespace at the agent and at the relay": test.#AddonRender & {
	addon: ".."
	parameter: {sinks: [_loki], namespaceRateLimit: 2000}
	expect: components: {
		vector: properties: values: extraContainers: [_, {env: [_, _, _, _, {name: "RATE", value: "2000"}]}]
		"vector-relay": properties: values: customConfig: transforms: {
			vector_limit: {type: "throttle", inputs: ["vector_in"], threshold: 2000, window_secs: 1, key_field: "{{ \"{{\" }} vector_namespace }}"}
			vector_pick: inputs: ["vector_limit"]
		}
	}
}

"lets only the agent and teams' aggregators reach the relay": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [_loki]
	expect: components: "vector-relay": properties: values: {
		extraObjects: [{
			kind: "NetworkPolicy"
			metadata: {name: "vector-relay", namespace: "vector"}
			spec: {
				podSelector: matchLabels: "app.kubernetes.io/instance": "vector-relay"
				ingress: [{
					from: [
						// Every agent: the shared one's release, and each dedicated one's.
						{podSelector: matchExpressions: [{key: "app.kubernetes.io/instance", operator: "In", values: ["vector"]}]},
						{namespaceSelector: {}, podSelector: matchLabels: "app.kubernetes.io/name": "vector-aggregator"},
					]
					ports: [{port: 6000}]
				}]
			}
		}, ...] @contains()
	}
}

"keeps teams' aggregators off the relay when told": test.#AddonRender & {
	addon: ".."
	parameter: {sinks: [_loki], relay: fromAggregators: false}
	expect: components: "vector-relay": properties: values: {
		extraObjects: [{
			kind: "NetworkPolicy"
			spec: ingress: [{from: [{podSelector: matchExpressions: [{values: ["vector"]}]}]}]
		}, ...] @contains()
	}
}

"lets the gate's sidecar read ConfigMaps in every namespace": test.#AddonRender & {
	addon: ".."
	expect: components: vector: properties: values: rbac: extraRules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
}

"lets only KubeVela write the ConfigMaps the gate reads": test.#AddonRender & {
	addon: ".."
	expect: components: vector: properties: values: {
		extraObjects: [{
			kind: "ValidatingAdmissionPolicy"
			metadata: name: "vector-configmaps"
			spec: {
				failurePolicy: "Fail"
				matchConstraints: {
					resourceRules: [{apiGroups: [""], apiVersions: ["v1"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["configmaps"]}]
					objectSelector: matchExpressions: [{key: "vector.addons.oam.dev/kind", operator: "Exists"}]
				}
				validations: [{expression: "request.userInfo.username in [\"system:serviceaccount:vela-system:kubevela-vela-core\"]"}]
			}
		}, {
			kind: "ValidatingAdmissionPolicyBinding"
			spec: {policyName: "vector-configmaps", validationActions: ["Deny"]}
		}, ...] @contains()
	}
}

"leaves the admission policy out when told": test.#AddonRender & {
	addon: ".."
	parameter: admissionPolicy: enabled: false
	expect: components: vector: properties: values: {
		extraObjects: [{kind: "ValidatingAdmissionPolicy"}, ...] @contains() @not()
	}
}

"a dedicated agent reads its namespace alone, keeping its place on disk apart": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: "team-bank": true
	expect: components: "vector-team-bank": {
		type: "helmchart"
		properties: {
			chart: source: "vector"
			release: {name: "vector-team-bank", namespace: "vector"}
			values: {
				role: "Agent"
				persistence: hostPath: path: "/var/lib/vector-team-bank"
				// Vector peaks well above its working size as it starts.
				resources: limits: memory: "512Mi"
				customConfig: sources: k8s: {
					extra_field_selector:            "metadata.namespace=team-bank"
					extra_label_selector:            "vector.dev/collect!=false"
					read_from:                       "end"
					glob_minimum_cooldown_ms:        5000
					extra_namespace_label_selector?: _|_
				}
				extraContainers: [{env: [_, _, _, {name: "NAMESPACE", value: "team-bank"}, _]}, {env: [_, _, _, _, {name: "SCOPE", value: "team-bank"}]}]
			}
		}
	}
}

"a dedicated agent's sidecar reads its namespace's ConfigMaps only": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: "team-bank": true
	expect: components: "vector-team-bank": properties: values: {
		extraObjects: [{
			kind: "Role"
			metadata: {name: "vector-team-bank-configmaps", namespace: "team-bank"}
			rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
		}, {
			kind: "RoleBinding"
			metadata: {name: "vector-team-bank-configmaps", namespace: "team-bank"}
			subjects: [{kind: "ServiceAccount", name: "vector-team-bank", namespace: "vector"}]
			roleRef: {kind: "Role", name: "vector-team-bank-configmaps"}
		}, ...] @contains()
	}
}

"hands a namespace to its dedicated agent once it has run two minutes without a restart": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: "team-bank": true
	expect: application: spec: {
		components: [{
			// A Job's pod template can't change, so another set of namespaces is another Job.
			name: =~"^vector-handover-[0-9a-f]{10}$"
			type: "task"
			dependsOn: ["vector-team-bank", "vector-handover-access"]
			properties: {
				image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
				env: [{name: "HOME", value: "/tmp"}, {name: "JOINING", value: "team-bank"}, {name: "LEAVING", value: ""}, {name: "SETTLE", value: "120"}, {name: "SWITCHBACK", value: "150"}]
			}
		}] @contains()
	}
}

for w in ["flux", "argo"] {
	"on \(w), the handover waits for the joining namespace's own agent, a component of its own": test.#AddonRender & {
		addon: ".."
		parameter: {installWith: w, dedicatedAgents: "team-bank": true}
		expect: {
			components: "vector-team-bank": {
				type: "k8s-objects"
				properties: objects: [{metadata: name: "vector-team-bank"}] @exact()
			}
			application: spec: components: [{
				name: =~"^vector-handover-[0-9a-f]{10}$"
				dependsOn: ["vector-team-bank", "vector-handover-access"] @exact()
			}] @contains()
		}
	}
}

"hands a namespace back to the shared agent, which KubeVela removes the dedicated one after": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: dedicatedAgents: {"team-bank": true, "team-api": true}
	// Set false, as the CLI can: it never removes a stored parameter.
	parameter: dedicatedAgents: {"team-bank": false, "team-api": true}
	expect: application: spec: {
		components: [{
			name: =~"^vector-handover-[0-9a-f]{10}$"
			dependsOn: ["vector-team-api", "vector-handover-access"]
			properties: env: [_, {name: "JOINING", value: "team-api"}, {name: "LEAVING", value: "team-bank"}, _, _]
		}] @contains()
	}
}

"the handover may label only the namespaces it moves": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: {"team-bank": true, "team-api": true}
	expect: components: "vector-handover-access": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [{apiGroups: [""], resources: ["namespaces"], resourceNames: ["team-api", "team-bank"], verbs: ["get", "patch"]}]
		}, ...] @contains()
	}
}

"no handover without dedicated agents": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{type: "task"}] @contains() @not()
	}
}

"refuses a sink name twice": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [_loki, _loki]
	expect: error: =~"sinks names platform-loki more than once"
}

"deploys to every cluster unless told which": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-vector", properties: clusterLabelSelector: {}}, ...] @contains()
	}
}

"refuses a dedicated agent for a name that is no namespace": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: "Team_Bank": true
	expect: error: =~"dedicatedAgents: Team_Bank is not a namespace name"
}

"runs every agent at the priority and from the registry it is given": test.#AddonRender & {
	addon: ".."
	parameter: {priorityClassName: "system-node-critical", imageRegistry: "mirror.example.com/timberio", imagePullSecrets: ["mirror"], dedicatedAgents: "team-bank": true}
	expect: components: {
		vector: properties: values: {priorityClassName: "system-node-critical", image: {repository: "mirror.example.com/timberio/vector", pullSecrets: [{name: "mirror"}]}}
		"vector-team-bank": properties: values: priorityClassName: "system-node-critical"
	}
}

"serves the log-metrics trait's metrics from every agent, on port 9598": test.#AddonRender & {
	addon: ".."
	parameter: dedicatedAgents: "team-bank": true
	expect: components: {
		vector: properties: values: {
			customConfig: {
				// Metrics pipelines are mtr_*, which must match something.
				transforms: mtr__none: {type: "log_to_metric", inputs: ["app__none"], metrics: [{type: "counter", field: "message", name: "none"}]}
				sinks: prom_exporter: {type: "prometheus_exporter", inputs: ["mtr_*"], address: "0.0.0.0:9598"}
			}
			podAnnotations: {"prometheus.io/scrape": "true", "prometheus.io/port": "9598"}
			podMonitor?: _|_
		}
		"vector-team-bank": properties: values: customConfig: sinks: prom_exporter: address: "0.0.0.0:9598"
	}
}

"makes a PodMonitor for each agent when asked": test.#AddonRender & {
	addon: ".."
	parameter: {podMonitor: true, dedicatedAgents: "team-bank": true}
	expect: components: {
		vector: properties: values: podMonitor: enabled:             true
		"vector-team-bank": properties: values: podMonitor: enabled: true
		"vector-relay"?: _|_
	}
}

"redacts what the platform asks at the relay, before any platform sink": test.#AddonRender & {
	addon: ".."
	parameter: {sinks: [_loki], namespaceRateLimit: 2000, redact: {emails: true, usSsns: true}, redactPatterns: ["\\bACME-[0-9]{8}\\b"]}
	expect: components: "vector-relay": properties: values: customConfig: transforms: {
		vector_redact: {
			type: "remap"
			inputs: ["vector_limit"]
			source: ". = redact(., filters: [r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}', \"us_social_security_number\", r'\\bACME-[0-9]{8}\\b'])"
		}
		vector_pick: inputs: ["vector_redact"]
	}
}

"redacts nothing unless asked": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [_loki]
	expect: components: "vector-relay": properties: values: customConfig: transforms: {
		vector_redact?: _|_
		vector_pick: inputs: ["vector_in"]
	}
}

"refuses a redact pattern with a quote, which would end its regex": test.#AddonRender & {
	addon: ".."
	parameter: {sinks: [_loki], redactPatterns: ["a'b"]}
	expect: error: =~"redactPatterns"
}

"a new agent has its teams' pipelines live before Vector reads a line, so a restart drops nothing": test.#AddonRender & {
	addon: ".."
	parameter: {sinks: [_loki], dedicatedAgents: "team-bank": true}
	expect: components: {
		vector: properties: values: initContainers: [{
			name:  "configmaps-init"
			image: "kiwigrid/k8s-sidecar:2.14.3"
			// Lists the ConfigMaps once and exits.
			env: [{name: "METHOD", value: "LIST"}] @contains()
		}, {
			name: "gate-init"
			env: [{name: "ONCE", value: "1"}] @contains()
		}]
		"vector-team-bank": properties: values: initContainers: [{name: "configmaps-init", env: [{name: "NAMESPACE", value: "team-bank"}] @contains()}, {name: "gate-init", env: [{name: "SCOPE", value: "team-bank"}] @contains()}]
	}
}

"with the Datadog Agent as the source, a collector Deployment takes its logs in place of the node agent": test.#AddonRender & {
	addon: ".."
	parameter: source: "datadog-agent"
	expect: components: vector: properties: values: {
		role:     "Stateless-Aggregator"
		replicas: 2
		service: {enabled: true, ports: [{name: "datadog", port: 8282, protocol: "TCP"}]}
		// The Datadog Agent leaves the collector's own logs out, so nothing it prints loops back to it.
		podAnnotations: "ad.datadoghq.com/logs_exclude": "true"
		persistence?: _|_
		customConfig: {
			sources: {
				dd: {type: "datadog_agent", address: "0.0.0.0:8282", disable_metrics: true, disable_traces: true, store_api_key: false}
				k8s?: _|_
			}
			transforms: {
				dd_checked: {type: "remap", inputs: ["dd"], source: =~"kube_namespace:"}
				// The gate's per-namespace feeds read k8s, as they do from the node agent.
				k8s: {type: "filter", inputs: ["dd_checked"], condition: "!exists(.vector_quarantine) && !exists(.vector_skip)"}
				dd_quarantine: {type: "filter", inputs: ["dd_checked"], condition: "exists(.vector_quarantine)"}
				mtr__quarantine: {
					type: "log_to_metric"
					inputs: ["dd_quarantine"]
					metrics: [{type: "counter", field: "vector_quarantine", name: "quarantined_events_total", tags: {claimed_namespace: =~"vector_claimed_namespace", reason: =~"vector_quarantine"}}]
				}
			}
		}
	}
}

"the Datadog Agent leaves the relay's logs out too, so its console sink isn't read back": test.#AddonRender & {
	addon: ".."
	parameter: {source: "datadog-agent", sinks: [_loki]}
	expect: components: "vector-relay": properties: values: podAnnotations: "ad.datadoghq.com/logs_exclude": "true"
}

"the collector takes logs from the Datadog Operator's agent pods unless told other labels": test.#AddonRender & {
	addon: ".."
	parameter: source: "datadog-agent"
	expect: components: vector: properties: values: {
		extraObjects: [{
			kind: "NetworkPolicy"
			spec: ingress: [{from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "datadog", podSelector: matchLabels: "agent.datadoghq.com/component": "agent"}]}]
		}, ...] @contains()
	}
}

"the collector takes logs from the Datadog Agent's pods alone": test.#AddonRender & {
	addon: ".."
	parameter: {source: "datadog-agent", datadogAgent: {namespace: "monitoring", podLabels: app: "datadog"}}
	expect: components: vector: properties: values: {
		extraObjects: [{
			kind: "NetworkPolicy"
			metadata: {name: "vector-collector", namespace: "vector"}
			spec: {
				podSelector: matchLabels: "app.kubernetes.io/instance": "vector"
				policyTypes: ["Ingress"]
				ingress: [{
					from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "monitoring", podSelector: matchLabels: app: "datadog"}]
					ports: [{port: 8282}]
				}]
			}
		}, ...] @contains()
	}
}

"the collector's sidecar may read the ConfigMaps the gate builds from": test.#AddonRender & {
	addon: ".."
	parameter: {source: "datadog-agent", datadogAgent: replicas: 3}
	expect: components: vector: properties: values: {
		replicas: 3
		extraObjects: [{
			kind: "ClusterRole"
			metadata: name: "vector-collector-configmaps"
			rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
		}, {
			kind: "ClusterRoleBinding"
			metadata: name: "vector-collector-configmaps"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "vector-collector-configmaps"}
			subjects: [{kind: "ServiceAccount", name: "vector", namespace: "vector"}]
		}, ...] @contains()
	}
}

"the node agent keeps reading node logs itself by default": test.#AddonRender & {
	addon: ".."
	expect: components: vector: properties: values: {
		role: "Agent"
		customConfig: {sources: dd?: _|_, transforms: dd_checked?: _|_}
		extraObjects: [...{metadata: name: !="vector-collector"}]
	}
}

"refuses dedicated agents with the Datadog Agent as the source": test.#AddonRender & {
	addon: ".."
	parameter: {source: "datadog-agent", dedicatedAgents: "team-bank": true}
	expect: error: =~"dedicatedAgents needs source vector"
}

"sends to Datadog from the relay, with the API key from the credentials Secret": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [{name: "datadog", type: "datadog", site: "datadoghq.eu", credentials: apiKey: "dd-api-key"}]
	expect: components: "vector-relay": properties: values: {
		extraVolumes: [{name: "sink-credentials", projected: sources: [{secret: {name: "vector-sink-credentials", items: [{key: "dd-api-key", path: "VECTOR_SINK_DATADOG_API_KEY"}]}}]}]
		customConfig: sinks: datadog: {
			type: "datadog_logs"
			inputs: ["vector_pick.datadog"]
			site:            "datadoghq.eu"
			default_api_key: "SECRET[credentials.VECTOR_SINK_DATADOG_API_KEY]"
		}
	}
}

"refuses a Datadog sink with no API key": test.#AddonRender & {
	addon: ".."
	parameter: sinks: [{name: "datadog", type: "datadog"}]
	expect: error: =~"sink datadog needs credentials.apiKey"
}

"checks for the alloy addon's log tailing ahead of the deploy": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		workflow: steps: [
			{name: "install-owners"},
			{name: "alloy-check", type: "vector-alloy-check"},
			{name: "deploy-deploy-vector", type: "deploy", properties: policies: ["vector-components", "deploy-vector"]},
			{name: "crate-vector"},
		] @exact()
		policies: [{type: "override", name: "vector-components", properties: selector: ["vector"]}, ...] @contains()
	}
}

"no alloy check with source datadog-agent: the Datadog Agent tails the logs": test.#AddonRender & {
	addon: ".."
	parameter: source: "datadog-agent"
	expect: application: spec: workflow: steps: [{type: "vector-alloy-check"}] @contains() @not()
}
