package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
)

// The relay's address is fixed, so the aggregators' definitions, which can't read the addon's parameters, can name it.
_namespace: _install.namespace

_install: {
	// The charts install no CRDs, so the owners check reads none.
	crdNames: []

	name:      "vector"
	namespace: "vector"
	chart: {
		source:  "vector"
		repoURL: "https://helm.vector.dev"
		version: parameter.version
		// The gate validates every config with Vector 0.63.
		minVersion: "0.63.0"
	}
	charts: [
		// Every release is of Vector's one chart.
		{name: "vector", values: _agent},
		if len(_sinks) > 0 {name: "vector-relay", source: "vector", values: _relay},
		for n in _dedicated {name: "vector-\(n)", source: "vector", values: (#Dedicated & {_ns: n}).out},
	]
	// Vector has no CRDs.
	keepCRDs: false
	// One log tailer per cluster: while the node agent tails pod logs, a step ahead of the deploy refuses it beside the
	// alloy addon's. With deploySteps set, the shared install leaves out the addon's own override, so output lists it.
	if !_datadog {
		deploySteps: [
			{name: "alloy-check", type: "vector-alloy-check"},
			{name: "deploy-deploy-vector", type: "deploy", properties: policies: [_install._ownComponents.name, "deploy-vector"]},
		]
	}
}

// _dedicated are the namespaces with an agent of their own, sorted, so the handover Job's name follows the set alone.
_dedicatedAgents: *parameter.dedicatedAgents | {}
_dedicated: list.SortStrings([for n, on in _dedicatedAgents if on {n}])

// Each namespace's feed, pipelines and routes are generated under these prefixes, which a team's names never take.
_sinks: *parameter.sinks | []
_sinkNames: [for s in _sinks {s.name}]
_problems: [
	for i, s in _sinks if list.Contains(list.Slice(_sinkNames, 0, i), s.name) {"sinks names \(s.name) more than once"},
	for s in _sinks if s.type != "s3" && s.type != "datadog" && s.type != "console" && s.endpoint == _|_ {"sink \(s.name) needs an endpoint"},
	for n, _ in _dedicatedAgents if !(n =~ "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$") || len(n) > 49 {"dedicatedAgents: \(n) is not a namespace name of 49 characters or fewer"},
	for s in _sinks if s.type == "s3" && (s.bucket == _|_ || s.region == _|_) {"sink \(s.name) needs a bucket and a region"},
	for s in _sinks if s.type == "datadog" && (s.credentials == _|_ || s.credentials.apiKey == _|_) {"sink \(s.name) needs credentials.apiKey, a key of the Secret vector-sink-credentials holding its API key"},
	if _datadog && len(_dedicated) > 0 {"dedicatedAgents needs source vector: with datadog-agent the Datadog Agent reads every node's logs"},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// With source datadog-agent the Datadog Agent reads the nodes' logs and a collector Deployment takes them, in place of
// the node agent, under the same release, so the relay's NetworkPolicy and the PodMonitor find it.
_datadog: parameter.source == "datadog-agent"

// _pods are the pod settings every agent shares.
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	if parameter.imagePullSecrets != _|_ {image: pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	if parameter.imageRegistry != _|_ {image: repository: *"\(parameter.imageRegistry)/vector" | _}
	resources: *{requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "512Mi"} | _
	if parameter.resources != _|_ {resources: parameter.resources}

	// The agent's own logs are never collected, so nothing it prints can loop back to it.
	podLabels: "vector.dev/collect": "false"
}

let Relay = len(_sinks) > 0

// #AgentConfig is an agent's base config: its source, and the sinks the gate's generated config feeds. The gate's
// per-namespace feeds read k8s: the kubernetes_logs source, or the collector's checked feed from the Datadog Agent.
#AgentConfig: {
	_source: {...}
	_collector: *false | bool
	out: {
		data_dir: "/vector-data-dir"
		if !_collector {
			// Vector looks for new log files once a minute by default, so a new pod's logs, or all of them after an
			// agent restarts, would wait that long.
			sources: k8s: {type: "kubernetes_logs", glob_minimum_cooldown_ms: 5000} & _source
		}
		if _collector {_collectorFeed}

		// Pipelines are app_* and metrics pipelines mtr_*, which must match something.
		transforms: {
			app__none: {type: "filter", inputs: ["k8s"], condition: "false"}
			mtr__none: {type: "log_to_metric", inputs: ["app__none"], metrics: [{type: "counter", field: "message", name: "none"}]}
		}
		sinks: {
			// Something must read the source while no route does.
			none: {type: "blackhole", inputs: ["k8s", if !Relay {"app_*"}], print_interval_secs: 0}
			// The log-metrics trait's metrics; the chart names its port prom-exporter, which its PodMonitor scrapes.
			prom_exporter: {type: "prometheus_exporter", inputs: ["mtr_*"], address: "0.0.0.0:9598"}
			if Relay {
				to_relay: {
					type: "vector"
					inputs: ["app_*"]
					address: "http://vector-relay.\(_namespace).svc:6000"
					healthcheck: enabled: false
					buffer: {type: "memory", max_events: 1000, when_full: "drop_newest"}
				}
			}
		}
	}
}

// _scraped is how Prometheus finds an agent's metrics.
_scraped: {
	podAnnotations: {"prometheus.io/scrape": "true", "prometheus.io/port": "9598"}
	if parameter.podMonitor {podMonitor: enabled: true}
}

// #Sidecars are the gate and the sidecar that copies the ConfigMaps it reads, for an agent reading scope ("ALL" for
// the shared one).
#Sidecars: {
	_scope: string
	let CMEnv = [
		{name: "LABEL", value: "vector.addons.oam.dev/kind"},
		{name: "FOLDER", value: "/staging"},
		{name: "RESOURCE", value: "configmap"},
		{name: "NAMESPACE", value: _scope},
		{name: "UNIQUE_FILENAMES", value: "true"},
	]
	let CM = {
		image: "kiwigrid/k8s-sidecar:2.14.3"
		resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "128Mi"}
		volumeMounts: [{name: "staging", mountPath: "/staging"}]
	}
	let GateEnv = [
		{name: "STAGING", value: "/staging"},
		{name: "LIVE", value: "/etc/vector-routes"},
		{name: "BASE", value: "/etc/vector/vector.yaml"},
		{name: "PLATFORM_SINKS", value: strings.Join(_sinkNames, " ")},
		if parameter.namespaceRateLimit != _|_ {{name: "RATE", value: "\(parameter.namespaceRateLimit)"}},
		if _scope != "ALL" {{name: "SCOPE", value: _scope}},
	]
	let Gate = {
		// The debian image has a shell, and validates as the agent would load it.
		image: "timberio/vector:0.63.0-debian"
		command: ["/gate/gate.sh"]
		resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "256Mi"}
		volumeMounts: [
			{name: "staging", mountPath: "/staging", readOnly: true},
			{name: "routes", mountPath: "/etc/vector-routes"},
			{name: "config", mountPath: "/etc/vector", readOnly: true},
			{name: "gate", mountPath: "/gate"},
		]
	}
	out: [
		{name: "configmaps", env: CMEnv} & CM,
		{name: "gate", env: GateEnv} & Gate,
	]
	// init runs both once before the agent starts, so its teams' pipelines are live before Vector reads a line: a line
	// read with no pipeline for it goes to the blackhole, and is never read again.
	init: [
		{name: "configmaps-init", env: [for e in CMEnv {e}, {name: "METHOD", value: "LIST"}]} & CM,
		{name: "gate-init", env: [for e in GateEnv {e}, {name: "ONCE", value: "1"}]} & Gate,
	]
	_gateMap: string
	volumes: [
		{name: "routes", emptyDir: {}},
		{name: "staging", emptyDir: {}},
		{name: "gate", configMap: {name: _gateMap, defaultMode: 493}},
	]
}

let Shared = #Sidecars & {_scope: "ALL", _gateMap: "vector-gate"}

_agent: _pods & _scraped & {
	// The gate's routes are a second config directory, watched.
	args: ["--config-dir", "/etc/vector/", "--config-dir", "/etc/vector-routes/", "--watch-config"]
	extraContainers: Shared.out
	initContainers:  Shared.init
	extraVolumes:    Shared.volumes
	extraVolumeMounts: [{name: "routes", mountPath: "/etc/vector-routes", readOnly: true}]
	extraObjects: [
		_gateMap & {metadata: name: "vector-gate"},
		if parameter.admissionPolicy.enabled for o in _admission {o},
		if _datadog for o in _collectorObjects {o},
	]
	if !_datadog {
		role: "Agent"
		rbac: extraRules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
		service: enabled:         false
		serviceHeadless: enabled: false
		customConfig: (#AgentConfig & {_source: {
			extra_namespace_label_selector: "vector.dev/collector!=dedicated"
			extra_label_selector:           "vector.dev/collect!=false"
		}}).out
	}
	if _datadog {
		role:     "Stateless-Aggregator"
		replicas: parameter.datadogAgent.replicas
		service: {enabled: true, ports: [{name: "datadog", port: 8282, protocol: "TCP"}]}
		// The Datadog Agent leaves the collector's own logs out, so nothing it prints loops back to it.
		podAnnotations: "ad.datadoghq.com/logs_exclude": "true"
		customConfig: (#AgentConfig & {_source: {}, _collector: true}).out
	}
}

// _collectorObjects are what the collector needs beyond the chart: only the Datadog Agent's pods may send to it, and
// the chart grants RBAC to the Agent role alone, so its sidecar's read of the ConfigMaps is granted here.
_collectorObjects: [{
	apiVersion: "networking.k8s.io/v1"
	kind:       "NetworkPolicy"
	metadata: {name: "vector-collector", namespace: _namespace}
	spec: {
		podSelector: matchLabels: "app.kubernetes.io/instance": "vector"
		policyTypes: ["Ingress"]
		ingress: [{
			from: [{
				namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.datadogAgent.namespace
				podSelector: matchLabels: [if parameter.datadogAgent.podLabels != _|_ {parameter.datadogAgent.podLabels}, {"agent.datadoghq.com/component": "agent"}][0]
			}]
			ports: [{port: 8282}]
		}]
	}
}, {
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRole"
	metadata: name: "vector-collector-configmaps"
	rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
}, {
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRoleBinding"
	metadata: name: "vector-collector-configmaps"
	roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "vector-collector-configmaps"}
	subjects: [{kind: "ServiceAccount", name: "vector", namespace: _namespace}]
}]

_gateMap: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: {name: string, namespace: _namespace}
	data: "gate.sh": _gateScript
}

// #Dedicated is a dedicated agent's values: its namespace alone, its own place on disk, and its own gate.
#Dedicated: {
	_ns: string
	let Name = "vector-\(_ns)"
	let Side = #Sidecars & {_scope: _ns, _gateMap: "\(Name)-gate"}
	out: _pods & _scraped & {
		role: "Agent"
		service: enabled:         false
		serviceHeadless: enabled: false
		args: ["--config-dir", "/etc/vector/", "--config-dir", "/etc/vector-routes/", "--watch-config"]
		persistence: hostPath: path: "/var/lib/\(Name)"
		customConfig: (#AgentConfig & {_source: {
			extra_field_selector: "metadata.namespace=\(_ns)"
			extra_label_selector: "vector.dev/collect!=false"
			// It starts after the shared agent has read the namespace: what came before is the shared agent's.
			read_from: "end"
		}}).out
		extraContainers: Side.out
		initContainers:  Side.init
		extraVolumes:    Side.volumes
		extraVolumeMounts: [{name: "routes", mountPath: "/etc/vector-routes", readOnly: true}]
		extraObjects: [_gateMap & {metadata: name: "\(Name)-gate"}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "\(Name)-configmaps", namespace: _ns}
			rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: "\(Name)-configmaps", namespace: _ns}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "\(Name)-configmaps"}
			subjects: [{kind: "ServiceAccount", name: Name, namespace: _namespace}]
		}]
	}
}

// Only KubeVela, and whoever the platform allows, writes what the agents' gates read.
_admission: [{
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicy"
	metadata: name: "vector-configmaps"
	spec: {
		failurePolicy: "Fail"
		matchConstraints: {
			resourceRules: [{apiGroups: [""], apiVersions: ["v1"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["configmaps"]}]
			objectSelector: matchExpressions: [{key: "vector.addons.oam.dev/kind", operator: "Exists"}]
		}
		validations: [{
			expression: "request.userInfo.username in \(json.Marshal(["system:serviceaccount:vela-system:kubevela-vela-core", if parameter.admissionPolicy.allowed != _|_ for a in parameter.admissionPolicy.allowed {a}]))"
			message:    "only KubeVela writes the ConfigMaps Vector's agents read: change the Application instead"
		}]
	}
}, {
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicyBinding"
	metadata: name: "vector-configmaps"
	spec: {policyName: "vector-configmaps", validationActions: ["Deny"]}
}]

// _field is a Vector template reading an event's field. The chart runs its config through Helm's tpl, so the braces are
// written for Helm to print.
_field: {
	_f:  string
	out: "{{ \"{{\" }} \(_f) }}"
}

// The relay runs the platform's sinks, so their credentials stay in the vector namespace. Vector leaves ${VAR} in a
// config unexpanded, so each credential is a file the config reads through the credentials secret backend.
#Credential: {
	sink: string
	key:  string
	file: "VECTOR_SINK_\(strings.ToUpper(strings.Replace(sink, "-", "_", -1)))_\(key)"
	out:  "SECRET[credentials.\(file)]"
}

// _redact are the relay's redact filters: regexes for each kind asked, Vector's own for US SSNs, then the platform's.
_redactRegexes: {
	emails:       #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
	cards:        #"\b(?:\d{4}[ -]){3}\d{4}\b|\b\d{16}\b"#
	jwts:         #"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#
	bearerTokens: #"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]+"#
	awsKeys:      #"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"#
}
_redact: [
	for k in ["emails", "cards", "jwts", "bearerTokens", "awsKeys"] if list.Contains(_redactOn, k) {"r'\(_redactRegexes[k])'"},
	if list.Contains(_redactOn, "usSsns") {"\"us_social_security_number\""},
	if parameter.redactPatterns != _|_ for r in parameter.redactPatterns {"r'\(r)'"},
]
let _redactOn = [if parameter.redact != _|_ for k, on in parameter.redact if on {k}]
let _limited = [if parameter.namespaceRateLimit != _|_ {"vector_limit"}, "vector_in"][0]

_relay: {
	role:     "Stateless-Aggregator"
	replicas: parameter.relay.replicas
	podLabels: "vector.dev/collect": "false"
	if _datadog {podAnnotations: "ad.datadoghq.com/logs_exclude": "true"}
	if parameter.imageRegistry != _|_ {image: repository: *"\(parameter.imageRegistry)/vector" | _}
	if parameter.imagePullSecrets != _|_ {image: pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	service: ports: [{name: "vector", port: 6000, protocol: "TCP"}]
	let Creds = [for s in _sinks if s.credentials != _|_ for k, secretKey in s.credentials {
		let Key = [
			if k == "user" {"USER"},
			if k == "password" {"PASSWORD"},
			if k == "accessKeyId" {"ACCESS_KEY_ID"},
			if k == "secretAccessKey" {"SECRET_ACCESS_KEY"},
			if k == "apiKey" {"API_KEY"},
		][0]
		{key: secretKey, path: (#Credential & {sink: s.name, key: Key}).file}
	}]
	if len(Creds) > 0 {
		extraVolumes: [{name: "sink-credentials", projected: sources: [{secret: {name: "vector-sink-credentials", items: Creds}}]}]
		extraVolumeMounts: [{name: "sink-credentials", mountPath: "/etc/vector-credentials", readOnly: true}]
	}
	customConfig: {
		data_dir: "/vector-data-dir"
		if len(Creds) > 0 {secret: credentials: {type: "directory", path: "/etc/vector-credentials"}}
		sources: vector_in: {type: "vector", address: "0.0.0.0:6000"}
		transforms: {
			if parameter.namespaceRateLimit != _|_ {
				vector_limit: {type: "throttle", inputs: ["vector_in"], threshold: parameter.namespaceRateLimit, window_secs: 1, key_field: (_field & {_f: "vector_namespace"}).out}
			}
			if len(_redact) > 0 {
				vector_redact: {
					type: "remap"
					inputs: [_limited]
					source: ". = redact(., filters: [\(strings.Join(_redact, ", "))])"
				}
			}
			vector_pick: {
				type: "route"
				inputs: [[if len(_redact) > 0 {"vector_redact"}, _limited][0]]
				route: {for s in _sinks {(s.name): "includes(array(.vector_platform_sinks) ?? [], \"\(s.name)\")"}}
			}
		}
		sinks: {for s in _sinks {(s.name): (#RelaySink & {_s: s}).out}}
	}
	extraObjects: [{
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: {name: "vector-relay", namespace: _namespace}
		spec: {
			podSelector: matchLabels: "app.kubernetes.io/instance": "vector-relay"
			policyTypes: ["Ingress"]
			ingress: [{
				from: [
					// Every agent's release is vector or vector-<namespace>.
					{podSelector: matchExpressions: [{key: "app.kubernetes.io/instance", operator: "In", values: ["vector", for n in _dedicated {"vector-\(n)"}]}]},
					if parameter.relay.fromAggregators {{namespaceSelector: {}, podSelector: matchLabels: "app.kubernetes.io/name": "vector-aggregator"}},
				]
				ports: [{port: 6000}]
			}]
		}
	}]
}

#RelaySink: {
	_s: #Sink
	let In = ["vector_pick.\(_s.name)"]
	let Basic = {
		if _s.credentials != _|_ if _s.credentials.user != _|_ {
			auth: {
				strategy: "basic"
				user: (#Credential & {sink: _s.name, key: "USER"}).out
				password: (#Credential & {sink: _s.name, key: "PASSWORD"}).out
			}
		}
	}
	out: {
		if _s.type == "loki" {
			Basic
			type:     "loki"
			inputs:   In
			endpoint: _s.endpoint
			encoding: codec: "json"
			labels: vector_namespace: (_field & {_f: "vector_namespace"}).out
		}
		if _s.type == "elasticsearch" {
			Basic
			type:   "elasticsearch"
			inputs: In
			endpoints: [_s.endpoint]
		}
		if _s.type == "http" {
			Basic
			type:   "http"
			inputs: In
			uri:    _s.endpoint
			encoding: codec: "json"
		}
		if _s.type == "s3" {
			type:   "aws_s3"
			inputs: In
			bucket: _s.bucket
			region: _s.region
			encoding: codec: "json"
			if _s.credentials != _|_ if _s.credentials.accessKeyId != _|_ {
				auth: {
					access_key_id: (#Credential & {sink: _s.name, key: "ACCESS_KEY_ID"}).out
					secret_access_key: (#Credential & {sink: _s.name, key: "SECRET_ACCESS_KEY"}).out
				}
			}
		}
		if _s.type == "datadog" {
			type:   "datadog_logs"
			inputs: In
			if _s.site != _|_ {site: _s.site}
			default_api_key: (#Credential & {sink: _s.name, key: "API_KEY"}).out
		}
		if _s.type == "console" {
			type:   "console"
			inputs: In
			encoding: codec: "json"
		}
	}
}

// The handover moves a namespace between the shared agent and its own: label it once its agent has run SETTLE
// seconds without a restart, and unlabel one leaving, then wait SWITCHBACK seconds before the workflow ends and
// KubeVela removes that agent, so its last batches reach the shared agent's buffers first.
let Previous = [if context.addon.previousParameters != _|_ if context.addon.previousParameters.dedicatedAgents != _|_ {
	[for n, on in context.addon.previousParameters.dedicatedAgents if on {n}]
}, []][0]
let Joining = _dedicated
let Leaving = list.SortStrings([for n in Previous if !list.Contains(Joining, n) {n}])
_handover: {
	let Spec = {
		type: "task"
		dependsOn: [
			if parameter.installWith == "vela" for n in Joining {"vector-\(n)"},
			if parameter.installWith != "vela" {"vector"},
			"vector-handover-access",
		]
		properties: {
			// Pinned by digest: kubectl, curl and yq.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", _handoverScript]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "JOINING", value: strings.Join(Joining, " ")},
				{name: "LEAVING", value: strings.Join(Leaving, " ")},
				{name: "SETTLE", value: "120"},
				{name: "SWITCHBACK", value: "150"},
			]
		}
		traits: [{type: "service-account", properties: name: "vector-handover"}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}

	// A Job's pod template can't change, so another set of namespaces is another Job.
	job: Spec & {name: "vector-handover-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	access: {
		name: "vector-handover-access"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: "vector-handover", namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: "vector-handover"
			rules: [{apiGroups: [""], resources: ["namespaces"], resourceNames: [for n in Joining {n}, for n in Leaving {n}], verbs: ["get", "patch"]}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: "vector-handover"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "vector-handover"}
			subjects: [{kind: "ServiceAccount", name: "vector-handover", namespace: "vela-system"}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "vector-handover", namespace: _namespace}
			rules: [{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["get", "list", "watch"]}, {apiGroups: [""], resources: ["pods"], verbs: ["get", "list"]}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: "vector-handover", namespace: _namespace}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "vector-handover"}
			subjects: [{kind: "ServiceAccount", name: "vector-handover", namespace: "vela-system"}]
		}]
	}
}

_handoverScript: """
	set -eu
	for ns in $JOINING; do
		[ "$(kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.vector\\.dev/collector}')" = dedicated ] && continue
		until kubectl -n vector get daemonset "vector-$ns" >/dev/null 2>&1; do sleep 5; done
		kubectl -n vector rollout status daemonset "vector-$ns" --timeout=10m
		sleep "$SETTLE"
		restarts=$(kubectl -n vector get pods -l "app.kubernetes.io/instance=vector-$ns" -o jsonpath='{range .items[*]}{.status.containerStatuses[*].restartCount}{" "}{end}')
		for r in $restarts; do
			[ "$r" = 0 ] || { echo "vector-$ns restarted within ${SETTLE}s: $ns stays with the shared agent"; exit 1; }
		done
		kubectl label namespace "$ns" vector.dev/collector=dedicated --overwrite
		echo "handed $ns to vector-$ns"
	done
	for ns in $LEAVING; do
		kubectl label namespace "$ns" vector.dev/collector- 2>/dev/null || true
		echo "handed $ns back to the shared agent"
		sleep "$SWITCHBACK"
	done
	"""

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall if len(Joining)+len(Leaving) > 0 {_handover.access},
			if parameter.chartInstall if len(Joining)+len(Leaving) > 0 {_handover.job},
		]
		policies: [for p in _install.policies {p}, if parameter.chartInstall if !_datadog {_install._ownComponents}, {
			type: "topology"
			name: "deploy-vector"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// Deleting a Job orphans its pods unless told otherwise.
			name: "vector-handover-clean-up"
			type: "garbage-collect"
			properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
		}]
	}
}
