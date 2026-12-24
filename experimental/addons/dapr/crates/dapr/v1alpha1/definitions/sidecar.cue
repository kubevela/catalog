sidecar: {
	type:        "trait"
	alias:       "Dapr Sidecar"
	description: "Gives the component's pods a Dapr sidecar, by the annotations Dapr's injector reads: the app id other apps call it by, the port it listens on, and the sidecar's settings."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		// The annotations are on the pod template, so pods restart to take the sidecar.
		podDisruptive: true
		// A trait's status sees only its own outputs, not the pods it annotates, so a sidecar that can't start shows
		// in the component's health, as a pod that isn't ready.
		status: {
			customStatus: #"""
				// The status sees the parameters as given, without their defaults.
				_id: *parameter.appId | context.name
				message: [
					if parameter.appPort != _|_ {"Dapr app \(_id), reached on port \(parameter.appPort) over \(*parameter.appProtocol | "http")"},
					"Dapr app \(_id), calling out only",
				][0]
				"""#
			details: #"""
				appId: *parameter.appId | context.name
				if parameter.appPort != _|_ {appPort: "\(parameter.appPort)"}
				appProtocol: *parameter.appProtocol | "http"
				if parameter.config != _|_ {config: parameter.config}
				"""#
		}
	}
}

template: {
	_res: *parameter.resources | {}
	_req: *_res.requests | {}
	_lim: *_res.limits | {}

	patch: spec: template: metadata: annotations: {
		"dapr.io/enabled":        "true"
		"dapr.io/app-id":         *parameter.appId | context.name
		"dapr.io/app-protocol":   parameter.appProtocol
		"dapr.io/log-level":      parameter.logLevel
		"dapr.io/enable-metrics": "\(parameter.enableMetrics)"
		if parameter.appPort != _|_ {"dapr.io/app-port": "\(parameter.appPort)"}
		if parameter.config != _|_ {"dapr.io/config": parameter.config}
		if parameter.jsonLogs {"dapr.io/log-as-json": "true"}
		if parameter.apiLogging {"dapr.io/enable-api-logging": "true"}
		if parameter.maxBodySize != _|_ {"dapr.io/max-body-size": parameter.maxBodySize}
		if parameter.appMaxConcurrency != _|_ {"dapr.io/app-max-concurrency": "\(parameter.appMaxConcurrency)"}
		if parameter.gracefulShutdownSeconds != _|_ {"dapr.io/graceful-shutdown-seconds": "\(parameter.gracefulShutdownSeconds)"}
		if parameter.appHealthCheckPath != _|_ {
			"dapr.io/enable-app-health-check": "true"
			"dapr.io/app-health-check-path":   parameter.appHealthCheckPath
		}
		if parameter.apiTokenSecret != _|_ {"dapr.io/api-token-secret": parameter.apiTokenSecret}
		if _req.cpu != _|_ {"dapr.io/sidecar-cpu-request": "\(_req.cpu)"}
		if _req.memory != _|_ {"dapr.io/sidecar-memory-request": _req.memory}
		if _lim.cpu != _|_ {"dapr.io/sidecar-cpu-limit": "\(_lim.cpu)"}
		if _lim.memory != _|_ {"dapr.io/sidecar-memory-limit": _lim.memory}
	}

	errs: [
		if parameter.appProtocol != "http" if parameter.appPort == _|_ {
			"appProtocol \(parameter.appProtocol) says how Dapr reaches the app, so it needs appPort"
		},
		if parameter.appHealthCheckPath != _|_ if parameter.appPort == _|_ {
			"appHealthCheckPath is checked on the app's port, so it needs appPort"
		},
	]

	parameter: {
		// +usage=The app id other apps invoke this one by and Components are scoped to, unique in the namespace. Default: the component's name
		// +ui:label=App ID
		appId?: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"
		// +usage=The port the app listens on, for Dapr to deliver invocations, pub/sub messages and input bindings to. Leave it unset for an app that only calls out
		// +ui:label=App Port
		appPort?: int & >=1 & <=65535
		// +usage=How Dapr reaches the app on appPort: http, grpc, or their TLS forms, https and grpcs, or h2c
		// +ui:label=App Protocol
		// +ui:optionLabel=http:HTTP
		// +ui:optionLabel=grpc:gRPC
		// +ui:optionLabel=https:HTTPS
		// +ui:optionLabel=grpcs:gRPC over TLS
		// +ui:optionLabel=h2c:HTTP/2 Cleartext
		appProtocol: *"http" | "grpc" | "https" | "grpcs" | "h2c"
		// +usage=The Dapr Configuration the sidecar takes its tracing, metrics, features and access control from, such as one from the dapr/v1alpha1/configuration component. Default: Dapr's defaults
		// +ui:label=Configuration
		config?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=How much the sidecar logs: debug, info, warn or error
		// +ui:advanced
		// +ui:label=Log Level
		logLevel: *"info" | "debug" | "warn" | "error"
		// +usage=Log as JSON rather than text
		// +ui:advanced
		// +ui:label=JSON Logs
		jsonLogs: *false | bool
		// +usage=Log every call the app makes to Dapr's API
		// +ui:advanced
		// +ui:label=API Logging
		apiLogging: *false | bool
		// +usage=Expose the sidecar's Prometheus metrics. Default: on
		// +ui:advanced
		// +ui:label=Metrics
		enableMetrics: *true | bool
		// +usage=Largest request or response body the sidecar takes, such as 4Mi. Default: Dapr's, 4Mi
		// +ui:advanced
		// +ui:label=Max Body Size
		// +ui:placeholder=4Mi
		maxBodySize?: =~"^[0-9]+([KMGT]i?)?$"
		// +usage=Most requests Dapr sends the app at once
		// +ui:advanced
		// +ui:label=App Max Concurrency
		appMaxConcurrency?: int & >=1
		// +usage=Seconds the sidecar waits on shutdown for calls in flight. Default: Dapr's, 5
		// +ui:advanced
		// +ui:label=Graceful Shutdown Seconds
		gracefulShutdownSeconds?: int & >=0
		// +usage=An HTTP path on appPort Dapr checks the app's health on, stopping delivery to an app that fails it. Default: no check
		// +ui:advanced
		// +ui:label=App Health Check Path
		// +ui:placeholder=/healthz
		appHealthCheckPath?: =~"^/"
		// +usage=A Secret in the namespace whose token key holds the token apps must send to the sidecar's API, as the dapr-api-token header. By name: the token itself never passes through the Application
		// +ui:advanced
		// +ui:label=API Token Secret
		apiTokenSecret?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=CPU and memory for the sidecar container
		// +ui:advanced
		// +ui:label=Sidecar Resources
		resources?: {
			// +usage=What the sidecar is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (100m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most the sidecar may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (300m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
	}
}
