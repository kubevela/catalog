instrumentation: {
	type:        "trait"
	description: "Configures Datadog for the component's workload through a DatadogInstrumentation: which tracing libraries Single Step Instrumentation injects, integration checks on its containers, and how their logs are collected."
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
				if parameter.checks != _|_ {
					checks: [for c in parameter.checks {
						integration:   c.integration
						containerName: [if c.container != _|_ {c.container}, context.name][0]
						if c.initConfig != _|_ {initConfig: c.initConfig}
						instances: c.instances
					}]
				}
				if parameter.logs != _|_ {
					logs: [for l in parameter.logs {
						containerName: [if l.container != _|_ {l.container}, context.name][0]
						for k in ["source", "service", "type", "path", "tags"] if l[k] != _|_ {(k): l[k]}
					}]
				}
			}
		}
	}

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
		}]
	}
}
