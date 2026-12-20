import "strings"

logs: {
	type:        "trait"
	description: "Sends the component's logs to the platform's sinks, through the vector addon's node agents: parsed, filtered, transformed and sampled on the way."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// A ConfigMap beside the workload: the pods are untouched.
		podDisruptive: false
		// A trait's status sees only its own outputs: whether the agents accepted the pipeline is in their gate's log.
		status: {
			customStatus: #"""
				import "strings"

				message: "Configured: to \(strings.Join(parameter.sinks, ", ")). The vector agents' gate logs say whether it was accepted."
				"""#
			details: #"""
				import "strings"

				sinks: strings.Join(parameter.sinks, ", ")
				"""#
		}
	}
}

template: {
	// Each format's parser, reading the line Kubernetes collected into .message.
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

	errs: [
		if len(parameter.sinks) == 0 {"sinks names no platform sink: name at least one, or use a vector/v1alpha1/aggregator component for sinks of your own"},
	]

	outputs: "vector-logs": {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "vector-logs-\(context.appName)-\(context.name)"
			namespace: context.namespace
			labels: "vector.addons.oam.dev/kind": "pipeline"
		}
		data: {
			app:       context.appName
			component: context.name
			sinks:     strings.Join(parameter.sinks, "\n")
			if parameter.multilineStart != _|_ {multiline: parameter.multilineStart}
			if parameter.sample != _|_ {
				sample: "\(parameter.sample.rate)"
				if parameter.sample.keep != _|_ {samplekeep: parameter.sample.keep}
			}
			vrl: strings.Join(_steps, "\n")
		}
	}

	parameter: {
		// +usage=Parse each line as this format, merging its fields into the event
		// +ui:label=Parse
		parse?: {
			// +usage=Format of the component's log lines
			// +ui:label=Format
			format: "json" | "logfmt" | "klog" | "syslog" | "nginx" | "apache"
		}
		// +usage=Keep only the events this VRL condition holds for, such as (to_int(.status) ?? 0) >= 400. Read after parsing. Vector refuses a condition that can fail, so convert a parsed field first, as to_int does here
		// +ui:label=Keep Only
		// +ui:placeholder=.level != "debug"
		keepOnly?: string
		// +usage=VRL run on each event kept, such as del(.card_number). Runs in the node agents' sandbox: it can't read their environment
		// +ui:label=Transform
		// +ui:type=TextArea
		transform?: string
		// +usage=Join lines into one event: a line matching this regex starts an event, and the lines after it join it until the next match, so a stack trace stays with its message. Such as ^\S for a trace indented under its first line, or ^\d{4}- for lines that start with a date. Lines of one container only, and no more than 2 seconds apart
		// +ui:label=Multiline Start
		// +ui:placeholder=^\S
		multilineStart?: =~"^[^'\n]+$"
		// +usage=Send one event in every rate, after the steps above, to cut a noisy component's volume. The log-metrics trait still counts every line
		// +ui:advanced
		// +ui:label=Sample
		sample?: {
			// +usage=Send one event in this many
			// +ui:label=Rate
			// +ui:placeholder=10
			rate: int & >=2
			// +usage=Send every event this VRL condition holds for, whatever the rate, such as .level == "error"
			// +ui:label=Always Keep
			// +ui:placeholder=.level == "error"
			keep?: string
		}
		// +usage=Platform sinks to send to, by the names the vector addon was enabled with
		// +ui:label=Sinks
		// +ui:placeholder=platform-loki
		sinks: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	}
}
