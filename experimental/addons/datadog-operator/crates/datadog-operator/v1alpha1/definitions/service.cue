import "encoding/json"

service: {
	type:        "trait"
	description: "Tags the component's workload for Datadog with unified service tagging (env, service, version), and asks the agent's admission controller to inject DD_ variables, the agent's socket and, for a language, Datadog's tracing library into its pods."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "cronjobs.batch", "jobs.batch"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the workload it patches, so the workload's health is on its component.
		status: {
			customStatus: #"""
				message: "Tagged for Datadog as service \([if parameter.service != _|_ {parameter.service}, context.name][0]), env \(parameter.env), version \(parameter.version)"
				"""#
			details: #"""
				service: [if parameter.service != _|_ {parameter.service}, context.name][0]
				env:     parameter.env
				version: parameter.version
				"""#
		}
	}
}

template: {
	_service: [if parameter.service != _|_ {parameter.service}, context.name][0]
	_tags: {
		"tags.datadoghq.com/env":     parameter.env
		"tags.datadoghq.com/service": _service
		"tags.datadoghq.com/version": parameter.version
	}
	_pod: metadata: {
		labels: _tags & {"admission.datadoghq.com/enabled": "\(parameter.admission)"}
		if parameter.language != _|_ || parameter.logsSource != _|_ {
			annotations: {
				if parameter.language != _|_ {"admission.datadoghq.com/\(parameter.language)-lib.version": parameter.libraryVersion}

				// Autodiscovery reads the logs settings of the container named after the component.
				if parameter.logsSource != _|_ {"ad.datadoghq.com/\(context.name).logs": json.Marshal([{source: parameter.logsSource, service: _service}])}
			}
		}
	}

	patch: {
		metadata: labels: _tags
		spec: {
			if context.output.spec.template != _|_ {template: _pod}
			if context.output.spec.jobTemplate != _|_ {
				jobTemplate: {
					metadata: labels: _tags
					spec: template:   _pod
				}
			}
		}
	}

	// A label value: up to 63 letters, digits, dashes, underscores and dots, starting and ending with a letter or digit.
	#Label: =~"^([A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?)?$" & =~"^.{0,63}$"

	parameter: {
		// +usage=Environment the service runs in, such as prod or staging
		// +ui:label=Env
		// +ui:placeholder=prod
		env: #Label
		// +usage=Service name in Datadog. Default: the component's name
		// +ui:label=Service
		service?: #Label
		// +usage=Version of the service, such as its image tag
		// +ui:label=Version
		// +ui:placeholder=1.4.2
		version: #Label
		// +usage=Language whose Datadog tracing library the admission controller injects into the pods: java, js, python, dotnet, ruby or php. Leave empty to inject none
		// +ui:label=Language
		language?: "java" | "js" | "python" | "dotnet" | "ruby" | "php"
		if language != _|_ {
			// +usage=Version of the library to inject, as its image tag, such as v1 or latest
			// +ui:label=Library Version
			libraryVersion: *"latest" | string
		}

		// +usage=Log source for the component's container, which picks Datadog's pipeline for its logs, such as nginx or java
		// +ui:label=Logs Source
		logsSource?: string
		// +usage=Let the admission controller inject into the pods. Set false to leave them to the agent's own settings
		// +ui:advanced
		// +ui:label=Admission
		admission: *true | bool
	}
}
