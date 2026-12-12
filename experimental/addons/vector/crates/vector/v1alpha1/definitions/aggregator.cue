import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"encoding/yaml"
	"list"
	"strings"
)

aggregator: {
	type:        "component"
	description: "A Vector aggregator of the team's own: the node agents send it every log of its namespace, and it parses, filters and sends them to sinks the team names, with credentials from Secrets in its namespace."
	attributes: {
		workload: definition: {apiVersion: "apps/v1", kind: "Deployment"}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: (*_s.readyReplicas | 0) >= context.output.spec.replicas && (*_s.updatedReplicas | 0) >= context.output.spec.replicas
				"""#
			customStatus: #"""
				import "strings"

				_s: *context.output.status | {}
				_ready: *_s.readyReplicas | 0
				_want: context.output.spec.replicas
				_sinks: strings.Join([for s in parameter.sinks {s.name}], ", ")
				_ns: [if context.output.metadata.namespace != _|_ {"-n \(context.output.metadata.namespace) "}, ""][0]
				message: [
					if _ready >= _want {"\(_ready)/\(_want) ready. Sinks: \(_sinks)"},
					"\(_ready)/\(_want) ready. If Vector refused its config: kubectl \(_ns)logs deploy/\(context.name)",
				][0]
				"""#
			details: #"""
				import "strings"

				sinks: strings.Join([for s in parameter.sinks {s.name}], ", ")
				"""#
		}
	}
}

template: {
	let Name = context.name
	let NS = context.namespace
	_labels: {
		"app.oam.dev/name":       context.appName
		"app.oam.dev/component":  Name
		"app.kubernetes.io/name": "vector-aggregator"
	}

	_parsers: {
		json:   "parse_json!(string!(.message))"
		logfmt: "parse_logfmt!(string!(.message))"
		klog:   "parse_klog!(string!(.message))"
		syslog: "parse_syslog!(string!(.message))"
		nginx:  "parse_nginx_log!(string!(.message), \"combined\")"
		apache: "parse_apache_log!(string!(.message), \"combined\")"
	}
	_steps: [
		if parameter.parse != _|_ {". = merge(., object!(\(_parsers[parameter.parse.format])))"},
		if parameter.keepOnly != _|_ {"if !(\(parameter.keepOnly)) { abort }"},
		if parameter.transform != _|_ {parameter.transform},
	]
	let Push = parameter.receive.http
	let Otlp = parameter.receive.otlp

	// What pods push: HTTP's events, and OpenTelemetry's logs (its metrics and traces go nowhere).
	let Pushed = [if Push {"vector_push"}, if Otlp {"vector_otlp.logs"}]

	// The ports pods push to, each with its name.
	let PushPorts = [if Push {{name: "http", port: 8080}}, if Otlp {{name: "otlp-grpc", port: 4317}}, if Otlp {{name: "otlp-http", port: 4318}}]

	// The agents' feed, joined into multiline events when asked; pushed events are whole already.
	let Feed = [if parameter.multilineStart != _|_ {"vector_multiline"}, "vector_dedupe"][0]

	// What the sinks read: the team's steps, or the feed itself.
	let Out = [
		if len(_steps) > 0 {"vector_steps"},
		if len(_steps) == 0 {Feed},
		if len(_steps) == 0 for p in Pushed {p},
	]

	// #File names a credential's file, and #Var reads it in the config. Vector leaves ${VAR} in a config unexpanded,
	// so the team's Secrets are mounted as files and read through the credentials secret backend.
	#File: {
		sink: string
		key:  string
		out:  "VECTOR_SINK_\(strings.ToUpper(strings.Replace(sink, "-", "_", -1)))_\(key)"
	}

	// Each sink type's credentials: the variable each key of the Secret becomes.
	_keys: {
		loki: {USER: "username", PASSWORD: "password"}
		elasticsearch: loki
		http:          loki
		datadog_logs: API_KEY: "api-key"
		s3: {ACCESS_KEY_ID: "access-key-id", SECRET_ACCESS_KEY: "secret-access-key"}
	}
	let Creds = [for s in parameter.sinks if s.credentials != _|_ if _keys[s.type] != _|_ {
		secret: {name: s.credentials.secret, items: [for k, dflt in _keys[s.type] {
			key: [if s.credentials[dflt] != _|_ {s.credentials[dflt]}, dflt][0]
			path: (#File & {sink: s.name, key: k}).out
		}]}
	}]
	#Var: {
		sink: string
		key:  string
		let S = sink
		let K = key
		out: "SECRET[credentials.\((#File & {sink: S, key: K}).out)]"
	}

	_sinks: {
		// OpenTelemetry's metrics and traces, which nothing reads: Vector warns of an output with no consumer.
		if Otlp {
			vector_otlp_unread: {type: "blackhole", inputs: ["vector_otlp.metrics", "vector_otlp.traces"], print_interval_secs: 0}
		}
		for s in parameter.sinks {
			let In = [if s.type == "platform" {["vector_platform_\(s.name)"]}, if s.only != _|_ {["vector_only_\(s.name)"]}, Out][0]
			let Basic = {
				if s.credentials != _|_ {
					auth: {strategy: "basic", user: (#Var & {sink: s.name, key: "USER"}).out, password: (#Var & {sink: s.name, key: "PASSWORD"}).out}
				}
			}
			(s.name): {
				if s.type == "loki" {
					type:     "loki"
					inputs:   In
					endpoint: s.endpoint
					encoding: codec: "json"
					labels: {namespace: "{{ kubernetes.pod_namespace }}", app: "{{ kubernetes.pod_labels.\"app.oam.dev/name\" }}"}
					Basic
				}
				if s.type == "elasticsearch" {
					type:   "elasticsearch"
					inputs: In
					endpoints: [s.endpoint]
					Basic
				}
				if s.type == "http" {
					type:   "http"
					inputs: In
					uri:    s.endpoint
					encoding: codec: "json"
					Basic
				}
				if s.type == "datadog_logs" {
					type:   "datadog_logs"
					inputs: In
					if s.site != _|_ {site: s.site}
					default_api_key: (#Var & {sink: s.name, key: "API_KEY"}).out
				}
				if s.type == "s3" {
					type:   "aws_s3"
					inputs: In
					bucket: s.bucket
					region: s.region
					encoding: codec: "json"
					if s.credentials != _|_ {
						auth: {access_key_id: (#Var & {sink: s.name, key: "ACCESS_KEY_ID"}).out, secret_access_key: (#Var & {sink: s.name, key: "SECRET_ACCESS_KEY"}).out}
					}
				}
				if s.type == "console" {
					type:   "console"
					inputs: In
					encoding: codec: "json"
				}
				if s.type == "platform" {
					type:    "vector"
					inputs:  In
					address: "http://vector-relay.vector.svc:6000"
					healthcheck: enabled: false
					buffer: {type: "memory", max_events: 1000, when_full: "drop_newest"}
				}
			}
		}
	}

	_config: {
		data_dir: "/vector-data-dir"
		if len(Creds) > 0 {secret: credentials: {type: "directory", path: "/etc/vector-credentials"}}
		sources: {
			vector_in: {type: "vector", address: "0.0.0.0:6000"}
			if Push {
				vector_push: {type: "http_server", address: "0.0.0.0:8080", decoding: codec: "json"}
			}
			if Otlp {
				vector_otlp: {type: "opentelemetry", grpc: address: "0.0.0.0:4317", http: address: "0.0.0.0:4318"}
			}
		}
		transforms: {
			// The agents resend what they can't confirm, and a namespace changing agents is read twice for a moment.
			vector_dedupe: {
				type: "dedupe"
				inputs: ["vector_in"]
				fields: match: ["kubernetes.pod_uid", "kubernetes.container_name", "timestamp", "message"]
				cache: num_events: parameter.dedupeCache
			}
			if parameter.multilineStart != _|_ {
				vector_multiline: {
					type: "reduce"
					inputs: ["vector_dedupe"]
					group_by: ["kubernetes.pod_uid", "kubernetes.container_name"]
					starts_when: "match(string(.message) ?? \"\", r'\(parameter.multilineStart)')"
					merge_strategies: message: "concat_newline"
					expire_after_ms: 2000
				}
			}
			if len(_steps) > 0 {
				vector_steps: {
					type: "remap"
					inputs: [Feed, for p in Pushed {p}]
					drop_on_abort: true
					source:        strings.Join(_steps, "\n")
				}
			}
			for s in parameter.sinks if s.only != _|_ {
				"vector_only_\(s.name)": {type: "filter", inputs: Out, condition: s.only}
			}
			for s in parameter.sinks if s.type == "platform" {
				"vector_platform_\(s.name)": {
					type: "remap"
					inputs: [if s.only != _|_ {["vector_only_\(s.name)"]}, Out][0]
					source: ".vector_platform_sinks = \(json.Marshal(s.platformSinks))\n.vector_namespace = \"\(NS)\""
				}
			}
		}
		sinks: _sinks
	}
	let Config = yaml.Marshal(_config)

	let Names = [for s in parameter.sinks {s.name}]
	errs: [
		for s in parameter.sinks if strings.HasPrefix(s.name, "vector_") {"sink \(s.name): vector_ is kept for the aggregator's own steps"},
		for i, s in parameter.sinks if list.Contains(list.Slice(Names, 0, i), s.name) {"sinks names \(s.name) more than once"},
		for s in parameter.sinks if s.type == "platform" if len(*s.platformSinks | []) == 0 {"sink \(s.name): platformSinks names none of the platform's sinks"},
		for s in parameter.sinks if list.Contains(["loki", "elasticsearch", "http"], s.type) if s.endpoint == _|_ {"sink \(s.name) needs an endpoint"},
		for s in parameter.sinks if s.type == "s3" if s.bucket == _|_ || s.region == _|_ {"sink \(s.name) needs a bucket and a region"},
	]

	output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: Name
		spec: {
			replicas: parameter.replicas
			selector: matchLabels: {"app.oam.dev/name": context.appName, "app.oam.dev/component": Name}
			template: {
				// The agents never collect the aggregator's own logs, so nothing it prints loops back.
				metadata: {
					labels: _labels & {"vector.dev/collect": "false"}
					// A new config rolls the pods.
					annotations: "vector.addons.oam.dev/config": strings.SliceRunes(hex.Encode(sha256.Sum256(Config)), 0, 16)
				}
				spec: {
					containers: [{
						name:  "vector"
						image: parameter.image
						args: ["--config", "/etc/vector/vector.yaml"]
						ports: [{name: "vector", containerPort: 6000}, for p in PushPorts {{name: p.name, containerPort: p.port}}]
						if parameter.resources != _|_ {resources: parameter.resources}
						volumeMounts: [
							{name: "config", mountPath: "/etc/vector", readOnly: true},
							{name: "data", mountPath: "/vector-data-dir"},
							if len(Creds) > 0 {{name: "sink-credentials", mountPath: "/etc/vector-credentials", readOnly: true}},
						]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
					securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
					volumes: [
						{name: "config", configMap: name: "\(Name)-vector"},
						{name: "data", emptyDir: {}},
						if len(Creds) > 0 {{name: "sink-credentials", projected: sources: Creds}},
					]
				}
			}
		}
	}

	outputs: {
		config: {
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: name:      "\(Name)-vector"
			data: "vector.yaml": Config
		}
		service: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: Name
			spec: {
				selector: {"app.oam.dev/name": context.appName, "app.oam.dev/component": Name}
				ports: [{name: "vector", port: 6000}, for p in PushPorts {p}]
			}
		}
		// The marker the agents' gate routes this namespace's logs by.
		marker: {
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "vector-aggregator-\(Name)", labels: "vector.addons.oam.dev/kind": "aggregator"}
			data: service: Name
		}
		"network-policy": {
			apiVersion: "networking.k8s.io/v1"
			kind:       "NetworkPolicy"
			metadata: name: "\(Name)-vector"
			spec: {
				podSelector: matchLabels: {"app.oam.dev/name": context.appName, "app.oam.dev/component": Name}
				policyTypes: ["Ingress"]
				ingress: [{
					from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "vector", podSelector: matchLabels: "app.kubernetes.io/name": "vector"}]
					ports: [{port: 6000}]
				}, if len(PushPorts) > 0 {{from: [{podSelector: {}}], ports: [for p in PushPorts {port: p.port}]}}]
			}
		}
	}

	parameter: {
		// +usage=Join lines into one event: a line matching this regex starts an event, and the lines after it join it until the next match, so a stack trace stays with its message. Such as ^\S for a trace indented under its first line, or ^\d{4}- for lines that start with a date. Lines of one container only, and no more than 2 seconds apart
		// +ui:label=Multiline Start
		// +ui:placeholder=^\S
		multilineStart?: =~"^[^'\n]+$"
		// +usage=Parse each line as this format, merging its fields into the event
		// +ui:label=Parse
		parse?: {
			// +usage=Format of the namespace's log lines
			// +ui:label=Format
			format: "json" | "logfmt" | "klog" | "syslog" | "nginx" | "apache"
		}
		// +usage=Keep only the events this VRL condition holds for, such as .level != "debug". Read after parsing
		// +ui:label=Keep Only
		keepOnly?: string
		// +usage=VRL run on each event kept, such as del(.card_number)
		// +ui:label=Transform
		// +ui:type=TextArea
		transform?: string
		// +usage=Where the logs go
		// +ui:label=Sinks
		// +ui:rowKey=name
		// +ui:itemLabel=name
		sinks: [...{
			// +usage=Name of the sink in the config
			// +ui:label=Name
			// +ui:placeholder=team-loki
			name: =~"^[a-z0-9][a-z0-9_-]*$"
			// +usage=Kind of sink. platform sends through the vector addon's relay to the platform's own sinks
			// +ui:label=Type
			type: "loki" | "elasticsearch" | "datadog_logs" | "http" | "s3" | "console" | "platform"
			// +usage=Where to send: the Loki, Elasticsearch or HTTP endpoint
			// +ui:label=Endpoint
			// +ui:showWhen=type in ["loki", "elasticsearch", "http"]
			endpoint?: string
			// +usage=Datadog site, such as datadoghq.eu
			// +ui:label=Site
			// +ui:showWhen=type == "datadog_logs"
			site?: string
			// +usage=S3 bucket
			// +ui:label=Bucket
			// +ui:showWhen=type == "s3"
			bucket?: string
			// +usage=S3 region
			// +ui:label=Region
			// +ui:showWhen=type == "s3"
			region?: string
			// +usage=Platform sinks to send to, by the names the vector addon was enabled with
			// +ui:label=Platform Sinks
			// +ui:showWhen=type == "platform"
			platformSinks?: [...string]
			// +usage=Keep only the events this VRL condition holds for, at this sink alone
			// +ui:label=Only Events Matching
			only?: string
			// +usage=Secret in the namespace holding the credentials. Its keys are username and password (Loki, Elasticsearch, HTTP), api-key (Datadog), or access-key-id and secret-access-key (S3), unless named here
			// +ui:label=Credentials
			// +ui:showWhen=type != "console" && type != "platform"
			credentials?: {
				// +usage=Secret name
				// +ui:label=Secret
				secret:                                                              string
				[=~"^(username|password|api-key|access-key-id|secret-access-key)$"]: string
			}
		}]
		// +usage=Take events pushed by pods in the namespace, as well as their logs
		// +ui:advanced
		// +ui:label=Receive
		receive: {
			// +usage=Take events pushed over HTTP as JSON, on port 8080
			// +ui:label=HTTP
			http: *false | bool
			// +usage=Take logs pushed by OpenTelemetry SDKs and collectors, over gRPC on port 4317 and HTTP on 4318
			// +ui:label=OpenTelemetry
			otlp: *false | bool
		}
		// +usage=Events remembered to drop a repeat. Raise it for a busy namespace, whose repeats come further apart
		// +ui:advanced
		// +ui:label=Dedupe Cache
		dedupeCache: *20000 | int & >=1000
		// +usage=Replicas of the aggregator
		// +ui:advanced
		// +ui:label=Replicas
		replicas: *1 | int & >=1
		// +usage=Vector image
		// +ui:advanced
		// +ui:label=Image
		image: *"timberio/vector:0.63.0-distroless-libc" | string
		// +usage=CPU and memory for each replica
		// +ui:advanced
		// +ui:label=Resources
		resources?: {
			requests?: {cpu?: string, memory?: string}
			limits?: {cpu?: string, memory?: string}
		}
	}
}
