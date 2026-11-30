"kagent-v1alpha1-mcp-server": {
	type:        "component"
	description: "An MCP server kagent runs in the cluster from an image: a kmcp MCPServer, run as a Deployment and Service, with a stdio server bridged to HTTP for agents to reach."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-mcp-server"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "mcp-server"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				// In the order kmcp works through them, so the first not done is the one to look at.
				_down: [for t in ["Accepted", "ResolvedRefs", "Programmed", "Ready"] for c in _conditions if c.type == t && c.status != "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {c.message},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					for c in _conditions if c.type == "Ready" && c.status == "True" {"Ready"},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				transport: context.output.spec.transportType
				image:     context.output.spec.deployment.image
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.http != _|_ if parameter.transport != "http" {
			"http applies to transport http, and this server's transport is \(parameter.transport)"
		},
	]

	_http: {
		port: *3000 | int
		path: *"/mcp" | string
		if parameter.http != _|_ {parameter.http}
	}

	output: {
		apiVersion: "kagent.dev/v1alpha1"
		kind:       "MCPServer"
		metadata: name: context.name
		spec: {
			transportType: parameter.transport
			if parameter.transport == "stdio" {stdioTransport: {}}
			if parameter.transport == "http" {httpTransport: {targetPort: _http.port, path: _http.path}}
			deployment: {
				image: parameter.image
				if parameter.command != _|_ {cmd: parameter.command}
				if parameter.args != _|_ {args: parameter.args}
				if parameter.transport == "http" {port: _http.port}
				if parameter.env != _|_ {env: parameter.env}
				if parameter.secretEnvFrom != _|_ {secretRefs: [for s in parameter.secretEnvFrom {name: s}]}
				if parameter.replicas != _|_ {replicas: parameter.replicas}
				if parameter.resources != _|_ {resources: parameter.resources}
			}
		}
	}

	parameter: {
		// +usage=Image the server runs, such as node:22-alpine for one started with npx
		// +ui:label=Image
		// +ui:placeholder=node:22-alpine
		image: string
		// +usage=Command to run, if not the image's own
		// +ui:label=Command
		// +ui:placeholder=npx
		command?: string
		// +usage=Arguments to the command
		// +ui:label=Arguments
		args?: [...string]
		// +usage=How the server speaks MCP: stdio on its standard input and output, which kmcp bridges to HTTP, or http, serving MCP over HTTP itself
		// +ui:label=Transport
		transport: *"stdio" | "http"
		// +usage=Where an http server listens, with transport http
		// +ui:label=HTTP
		http?: {
			// +usage=Port the server listens on. Default: 3000
			// +ui:label=Port
			port?: int & >=1 & <=65535
			// +usage=Path of its MCP endpoint. Default: /mcp
			// +ui:label=Path
			path?: string
		}
		// +usage=Environment for settings. Put keys and tokens in a Secret and name it in secretEnvFrom
		// +ui:label=Env
		env?: [string]: string
		// +usage=Secrets in this namespace loaded whole as environment variables, for the server's keys and tokens
		// +ui:label=Secret Env From
		secretEnvFrom?: [...string]
		// +usage=Replicas of the server
		// +ui:advanced
		// +ui:label=Replicas
		replicas?: int & >=1
		// +usage=CPU and memory for the server's pod
		// +ui:advanced
		// +ui:label=Resources
		resources?: {
			// +usage=What the pod is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=100m
				// +ui:label=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=128Mi
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most the pod may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=500m
				// +ui:label=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=256Mi
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
	}
}
