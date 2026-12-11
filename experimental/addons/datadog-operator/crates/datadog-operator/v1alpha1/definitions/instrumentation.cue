instrumentation: {
	type:        "trait"
	description: "Configures Datadog for the component's workload through a DatadogInstrumentation: which tracing libraries Single Step Instrumentation injects, integration checks and OpenMetrics endpoints on its containers, and how their logs are collected and filtered."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		podDisruptive: true
		status: {
			healthPolicy: #"""
				_conditions: *context.outputs.instrumentation.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "ChecksReady" && c.status != "True" {c}]) == 0
				"""#
			customStatus: #"""
				_conditions: *context.outputs.instrumentation.status.conditions | []
				_down: [for c in _conditions if c.type == "ChecksReady" && c.status != "True" {c}]
				_ready: [for c in _conditions if c.type == "ChecksReady" && c.status == "True" {c}]
				message: [
					for c in _down if c.message != "" {"ChecksReady: \(c.message)"},
					for c in _down {"ChecksReady: \(c.reason)"},
					if len(_ready) > 0 {"Checks ready"},
					"Applied",
				][0]
				"""#
			details: #"""
				$checks: *context.outputs.instrumentation.spec.config.checks | []
				checks: "\(len($checks))"
				"""#
		}
	}
}

template: {
	outputs: instrumentation: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogInstrumentation"
		metadata: name: context.name
		spec: {
			targetRef: {apiVersion: context.output.apiVersion, kind: context.output.kind, name: context.name}
			config: {
				if parameter.apm != _|_ {
					apm: {
						enabled: parameter.apm.enabled
						if parameter.apm.tracers != _|_ {ddTraceVersions: parameter.apm.tracers}
						if parameter.apm.env != _|_ {ddTraceConfigs: parameter.apm.env}
					}
				}
				if parameter.checks != _|_ || parameter.openmetrics != _|_ {
					checks: [for c in *parameter.checks | [] {
						integration: c.integration
						containerName: [if c.container != _|_ {c.container}, context.name][0]
						if c.initConfig != _|_ {initConfig: c.initConfig}
						instances: c.instances
						if c.tagCardinality != _|_ {checkTagCardinality: c.tagCardinality}
						if c.ignoreAutodiscoveryTags != _|_ {ignoreAutodiscoveryTags: c.ignoreAutodiscoveryTags}
					}, for m in *parameter.openmetrics | [] {
						integration: "openmetrics"
						containerName: [if m.container != _|_ {m.container}, context.name][0]
						// %%port_<name>%% is the container port of that name, which the container must declare.
						_port: [if (m.port & string) != _|_ {"%%port_\(m.port)%%"}, "\(m.port)"][0]
						instances: [{
							openmetrics_endpoint: "http://%%host%%:\(_port)\(m.path)"
							namespace:            m.namespace
							metrics:              m.metrics
							if m.excludeMetrics != _|_ {exclude_metrics: m.excludeMetrics}
						}]
					}]
				}
				if parameter.logs != _|_ {
					logs: [for l in parameter.logs {
						containerName: [if l.container != _|_ {l.container}, context.name][0]
						for k in ["source", "service", "type", "path", "tags", "encoding"] if l[k] != _|_ {(k): l[k]}
						if l.autoMultiLine != _|_ {auto_multi_line_detection: l.autoMultiLine}
						if l.excludePaths != _|_ {exclude_paths: l.excludePaths}
						if l.rules != _|_ {
							log_processing_rules: [for r in l.rules {
								type: _ruleTypes[r.type]
								name: r.name
								if r.pattern != _|_ {pattern: r.pattern}
								if r.replacement != _|_ {replace_placeholder: r.replacement}
							}]
						}
					}]
				}
			}
		}
	}

	// Datadog's log_processing_rules type for each rule type.
	_ruleTypes: {
		exclude:          "exclude_at_match"
		include:          "include_at_match"
		mask:             "mask_sequences"
		multiLine:        "multi_line"
		excludeTruncated: "exclude_truncated"
	}

	errs: [
		for l in *parameter.logs | [] if l.encoding != _|_ if (*l.type | "") != "file" {"encoding is for type file: the agent reads a container's output as UTF-8"},
		for l in *parameter.logs | [] for r in *l.rules | [] if r.type == "excludeTruncated" && r.pattern != _|_ {"excludeTruncated takes no pattern: it drops the lines the agent truncated"},
		for l in *parameter.logs | [] for r in *l.rules | [] if r.type != "excludeTruncated" && r.pattern == _|_ {"\(r.type) rule \(r.name) needs a pattern"},
		for l in *parameter.logs | [] for r in *l.rules | [] if r.type == "mask" && r.replacement == _|_ {"mask rule \(r.name) needs a replacement, the text each match becomes"},
		for l in *parameter.logs | [] for r in *l.rules | [] if r.type != "mask" && r.replacement != _|_ {"replacement is for mask rules, not \(r.type) rule \(r.name)"},
		for l in *parameter.logs | [] for i, r in *l.rules | [] for j, o in l.rules if j < i && o.name == r.name {"rule \(r.name) is named twice in one container's logs"},
	]

	parameter: {
		// +usage=Tracing libraries Single Step Instrumentation injects into the workload's pods
		// +ui:label=APM
		apm?: {
			// +usage=Inject them. Set false to keep a namespace-wide instrumentation off this workload
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Library version per language, such as 1 or 1.45.0
			// +ui:label=Tracers
			tracers?: close({
				// +usage=Java library version
				// +ui:label=Java
				java?: string
				// +usage=Node.js library version
				// +ui:label=JavaScript
				js?: string
				// +usage=Python library version
				// +ui:label=Python
				python?: string
				// +usage=.NET library version
				// +ui:advanced
				// +ui:label=.NET
				dotnet?: string
				// +usage=Ruby library version
				// +ui:advanced
				// +ui:label=Ruby
				ruby?: string
				// +usage=PHP library version
				// +ui:advanced
				// +ui:label=PHP
				php?: string
			})
			// +usage=Tracer settings, as environment variables such as DD_TRACE_SAMPLE_RATE
			// +ui:label=Environment
			// +ui:rowKey=name
			// +ui:itemLabel=name
			env?: [...{
				// +usage=Variable name
				// +ui:label=Name
				name: string
				// +usage=Its value
				// +ui:label=Value
				value: string
			}]
		}
		// +usage=Datadog integration checks the agent runs against the workload's containers
		// +ui:label=Checks
		// +ui:itemLabel=integration
		checks?: [...{
			// +usage=Integration name, such as redisdb or nginx
			// +ui:label=Integration
			// +ui:placeholder=redisdb
			integration: string
			// +usage=Container the check targets. Default: the component's own
			// +ui:label=Container
			container?: string
			// +usage=The integration's init_config, as its docs give it
			// +ui:type=YAML
			// +ui:label=Init Config
			initConfig?: {...}
			// +usage=The integration's instances, as its docs give them; %%host%% and %%port%% stand for the container's
			// +ui:type=YAML
			// +ui:label=Instances
			instances: [...{...}]
			// +usage=Which tags the check's metrics carry from the container: low, orchestrator (adds the pod), or high (adds the container). Default: the agent's
			// +ui:advanced
			// +ui:label=Tag Cardinality
			tagCardinality?: "low" | "orchestrator" | "high"
			// +usage=Leave out the tags the agent takes from the container, keeping only the check's own
			// +ui:advanced
			// +ui:label=Ignore Autodiscovery Tags
			ignoreAutodiscoveryTags?: bool
		}]
		// +usage=Prometheus or OpenMetrics endpoints the agent scrapes into Datadog, each as an openmetrics check
		// +ui:label=OpenMetrics
		// +ui:itemLabel=namespace
		openmetrics?: [...{
			// +usage=Container serving the metrics. Default: the component's own
			// +ui:advanced
			// +ui:label=Container
			container?: string
			// +usage=Port by the name the container declares, or its number. A port given by name must be declared on the container, as a webservice's ports are
			// +ui:label=Port
			// +ui:placeholder=metrics or 9090
			port: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" | int & >=1 & <=65535
			// +usage=Path the metrics are served on. Default: /metrics
			// +ui:label=Path
			// +ui:placeholder=/metrics
			path: *"/metrics" | =~"^/"
			// +usage=Prefix on every metric's name in Datadog, such as shop for shop.http_requests_total
			// +ui:label=Namespace
			// +ui:placeholder=shop
			namespace: =~"^[a-zA-Z][a-zA-Z0-9_.]*$"
			// +usage=Metrics to keep: names, regexes such as http_.*, or a map renaming one, such as go_goroutines: goroutines. Each kept metric is a Datadog custom metric, so .* keeps all and can cost a lot
			// +ui:type=YAML
			// +ui:label=Metrics
			metrics: [string | {[string]: string}, ...string | {[string]: string}]
			// +usage=Metrics to drop from those kept, by name or regex
			// +ui:advanced
			// +ui:label=Exclude Metrics
			excludeMetrics?: [...string]
		}]
		// +usage=How the agent collects each container's logs
		// +ui:label=Logs
		// +ui:itemLabel=source
		logs?: [...{
			// +usage=Container the settings are for. Default: the component's own
			// +ui:label=Container
			container?: string
			// +usage=Log source, which picks Datadog's pipeline for them, such as nginx or java
			// +ui:label=Source
			source?: string
			// +usage=Service the logs belong to
			// +ui:label=Service
			service?: string
			// +usage=Where the logs come from, such as file; default: the container's output
			// +ui:advanced
			// +ui:label=Type
			type?: string
			// +usage=File to tail, with type file
			// +ui:advanced
			// +ui:label=Path
			path?: string
			// +usage=More tags on the logs, as key:value
			// +ui:label=Tags
			tags?: [...string]
			// +usage=Rules the agent applies to each line in order, before sending it: exclude drops lines matching the pattern, include keeps only lines matching every include, mask replaces each match, multiLine starts a new log at each match, excludeTruncated drops lines the agent cut short. Patterns are Go regular expressions
			// +ui:label=Rules
			// +ui:rowKey=name
			// +ui:itemLabel=name
			rules?: [...{
				// +usage=What the rule does
				// +ui:label=Type
				// +ui:optionLabel=exclude:Exclude
				// +ui:optionLabel=include:Include
				// +ui:optionLabel=mask:Mask
				// +ui:optionLabel=multiLine:Multi-line
				// +ui:optionLabel=excludeTruncated:Exclude Truncated
				type: "exclude" | "include" | "mask" | "multiLine" | "excludeTruncated"
				// +usage=Name of the rule, unique in this container's logs
				// +ui:label=Name
				// +ui:placeholder=health-checks
				name: =~"^[a-zA-Z0-9_-]+$"
				// +usage=Go regular expression the rule matches. A multiLine pattern must match the start of a log's first line
				// +ui:label=Pattern
				// +ui:placeholder=GET /healthz
				// +ui:showWhen=type != "excludeTruncated"
				pattern?: string
				// +usage=Text each match becomes, which may use the pattern's groups as $1 or ${1}
				// +ui:label=Replacement
				// +ui:placeholder=[redacted]
				// +ui:showWhen=type == "mask"
				replacement?: string
			}]
			// +usage=Let the agent join lines it detects as one log, such as a stack trace. Default: the agent's, on from Agent 7.82
			// +ui:advanced
			// +ui:label=Auto Multi-line
			autoMultiLine?: bool
			// +usage=Files to leave out when path has wildcards
			// +ui:advanced
			// +ui:label=Exclude Paths
			// +ui:showWhen=type == "file"
			excludePaths?: [...string]
			// +usage=Encoding of the file, for one that isn't UTF-8
			// +ui:advanced
			// +ui:label=Encoding
			// +ui:showWhen=type == "file"
			encoding?: "utf-16-le" | "utf-16-be" | "shift-jis"
		}]
	}
}
