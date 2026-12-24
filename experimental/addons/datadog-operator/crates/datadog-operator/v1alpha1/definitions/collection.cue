import "encoding/json"

collection: {
	type:        "trait"
	description: "Sets what the Datadog agent collects from the component's pods, through the annotations it reads on them: logs and metrics on or off, per pod or per container, extra tags on everything they send, and how they reach the agent."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "cronjobs.batch", "jobs.batch"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the workload it patches, so it reports what it asked for.
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				import "strings"

				_off: {
					"true": {"true": "", "false": "metrics not collected"}
					"false": {"true": "logs not collected", "false": "logs and metrics not collected"}
				}
				_pod: {
					"true": {"true": "Logs and metrics collected", "false": "Metrics not collected"}
					"false": {"true": "Logs not collected", "false": "Logs and metrics not collected"}
				}["\(*parameter.logs | true)"]["\(*parameter.metrics | true)"]
				_tags: [for k, _ in *parameter.tags | {} {k}]
				_parts: [
					_pod + [if len(_tags) > 0 {", tagged \(strings.Join(_tags, ", "))"}, ""][0],
					for c in *parameter.containers | [] if _off["\(*c.logs | true)"]["\(*c.metrics | true)"] != "" {
						"container \(c.name): \(_off["\(*c.logs | true)"]["\(*c.metrics | true)"])"
					},
				]
				message: strings.Join(_parts, "; ")
				"""#
			details: #"""
				logs:    "\(*parameter.logs | true)"
				metrics: "\(*parameter.metrics | true)"
				"""#
		}
	}
}

template: {
	_annotations: {
		if !parameter.logs {"ad.datadoghq.com/logs_exclude": "true"}
		if !parameter.metrics {"ad.datadoghq.com/metrics_exclude": "true"}
		if parameter.tags != _|_ {"ad.datadoghq.com/tags": json.Marshal(parameter.tags)}
		for c in *parameter.containers | [] {
			if c.logs != _|_ if !c.logs {"ad.datadoghq.com/\(c.name).logs_exclude": "true"}
			if c.metrics != _|_ if !c.metrics {"ad.datadoghq.com/\(c.name).metrics_exclude": "true"}
			if c.tags != _|_ {"ad.datadoghq.com/\(c.name).tags": json.Marshal(c.tags)}
		}
	}
	_pod: metadata: {
		if len(_annotations) > 0 {annotations: _annotations}
		if parameter.configMode != _|_ {labels: "admission.datadoghq.com/config.mode": parameter.configMode}
	}

	patch: spec: {
		if context.output.spec.template != _|_ {template: _pod}
		if context.output.spec.jobTemplate != _|_ {jobTemplate: spec: template: _pod}
	}

	errs: [for i, c in *parameter.containers | [] for j, o in parameter.containers if j < i && o.name == c.name {"container \(c.name) is named twice: give each container one entry"}]

	parameter: {
		// +usage=Collect the pods' logs. Set false to keep them out of Datadog
		// +ui:label=Logs
		logs: *true | bool
		// +usage=Collect the pods' metrics, from the agent's checks and the containers. Set false to keep them out of Datadog
		// +ui:label=Metrics
		metrics: *true | bool
		// +usage=Tags on every metric, log and trace from the pods, such as team: shop. Values may use the agent's template variables, such as %%host%%, from Agent 7.77
		// +ui:label=Tags
		tags?: [string]: string
		// +usage=Settings for one container, over the pods' own
		// +ui:advanced
		// +ui:label=Containers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		containers?: [...{
			// +usage=Container name
			// +ui:label=Name
			// +ui:placeholder=proxy
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Collect its logs. Set false to keep them out
			// +ui:label=Logs
			logs?: bool
			// +usage=Collect its metrics. Set false to keep them out
			// +ui:label=Metrics
			metrics?: bool
			// +usage=Tags on everything from this container
			// +ui:label=Tags
			tags?: [string]: string
		}]
		// +usage=How the pods' tracers and DogStatsD clients reach the agent, which the admission controller sets: hostip (the node's IP), service (a Service in front of the agent), socket (a Unix socket from the node) or csi. Default: the agent's
		// +ui:advanced
		// +ui:label=Config Mode
		// +ui:optionLabel=hostip:Host IP
		// +ui:optionLabel=service:Service
		// +ui:optionLabel=socket:Socket
		// +ui:optionLabel=csi:CSI
		configMode?: "hostip" | "service" | "socket" | "csi"
	}
}
