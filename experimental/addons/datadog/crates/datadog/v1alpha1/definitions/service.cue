import (
	"encoding/json"
	"strings"
)

service: {
	type:        "trait"
	alias:       "Datadog Service"
	description: "Connects the component's container to the Datadog agent running on each node, without datadog-operator's admission controller: unified service tagging (env, service, version) as labels and DD_ variables, the agent's sockets or the node's address for traces and metrics, and its logs' source."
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
				agent: [if parameter.agent != _|_ {parameter.agent}, "socket"][0]
				"""#
		}
	}
}

template: {
	_service: [if parameter.service != _|_ {parameter.service}, context.name][0]
	_container: [if parameter.container != _|_ {parameter.container}, context.name][0]
	_tags: {
		"tags.datadoghq.com/env":     parameter.env
		"tags.datadoghq.com/service": _service
		"tags.datadoghq.com/version": parameter.version
	}
	_env: [
		{name: "DD_ENV", value: parameter.env},
		{name: "DD_SERVICE", value: _service},
		{name: "DD_VERSION", value: parameter.version},
		if parameter.agent == "socket" {{name: "DD_TRACE_AGENT_URL", value: "unix://\(parameter.socketPath)/apm.socket"}},
		if parameter.agent == "socket" {{name: "DD_DOGSTATSD_URL", value: "unix://\(parameter.socketPath)/dsd.socket"}},
		if parameter.agent == "hostIP" {{name: "DD_AGENT_HOST", valueFrom: fieldRef: fieldPath: "status.hostIP"}},
		if parameter.tags != _|_ {{name: "DD_TAGS", value: strings.Join([for k, v in parameter.tags {"\(k):\(v)"}], ",")}},
		if parameter.serviceMapping != _|_ {{name: "DD_TRACE_SERVICE_MAPPING", value: strings.Join([for k, v in parameter.serviceMapping {"\(k):\(v)"}], ",")}},
		if parameter.logsInjection {{name: "DD_LOGS_INJECTION", value: "true"}},
	]
	_pod: {
		metadata: {
			labels: _tags
			// Autodiscovery reads the logs settings of the container by its name.
			if parameter.logsSource != _|_ {
				annotations: "ad.datadoghq.com/\(_container).logs": json.Marshal([{source: parameter.logsSource, service: _service}])
			}
		}
		spec: {
			// +patchKey=name
			containers: [{
				name: _container
				// +patchKey=name
				env: _env
				if parameter.agent == "socket" {
					// +patchKey=name
					volumeMounts: [{name: "datadog-sockets", mountPath: parameter.socketPath, readOnly: true}]
				}
			}]
			if parameter.agent == "socket" {
				// +patchKey=name
				volumes: [{name: "datadog-sockets", hostPath: {path: parameter.socketPath, type: "DirectoryOrCreate"}}]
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
		// +usage=How the tracer and DogStatsD reach the node's agent: socket, through the agent's Unix sockets on the node, or hostIP, over the network to the node's address
		// +ui:label=Agent
		// +ui:optionLabel=socket:Agent sockets
		// +ui:optionLabel=hostIP:Node address
		agent: *"socket" | "hostIP"
		if agent == "socket" {
			// +usage=Directory on the node holding the agent's apm.socket and dsd.socket, mounted at the same path. Default: /var/run/datadog
			// +ui:label=Socket Path
			// +ui:advanced
			socketPath: *"/var/run/datadog" | =~"^/[^,]*[^/]$"
		}

		// +usage=Log source for the container, which picks Datadog's pipeline for its logs, such as nginx or java
		// +ui:label=Logs Source
		logsSource?: =~"\\S"
		// +usage=Container to connect. Default: the one named for the component
		// +ui:label=Container
		// +ui:advanced
		container?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Extra tags for everything the service sends, as key and value
		// +ui:label=Tags
		// +ui:advanced
		tags?: [string]: string
		// +usage=Renames the services the tracer names after what the service calls, such as redis to shop-redis
		// +ui:label=Service Mapping
		// +ui:advanced
		serviceMapping?: [string]: string
		// +usage=Put trace and span ids in the service's logs, so Datadog links logs and traces
		// +ui:label=Logs Injection
		// +ui:advanced
		logsInjection: *false | bool
	}
}
