"http-route": {
	type:        "trait"
	description: "Routes HTTP requests from a Gateway to the component's Service, by host name and path: a Gateway API HTTPRoute."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_parents: *context.outputs.route.status.parents | []
				_bad: [for p in _parents for c in p.conditions if (c.type == "Accepted" || c.type == "ResolvedRefs") && c.status != "True" {c}]
				isHealth: len(_parents) > 0 && len(_bad) == 0
				"""#
			customStatus: #"""
				_parents: *context.outputs.route.status.parents | []
				_bad: [for p in _parents for c in p.conditions if (c.type == "Accepted" || c.type == "ResolvedRefs") && c.status != "True" {c}]
				message: [
					for c in _bad if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _bad if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if len(_parents) > 0 {"Accepted"},
					"Waiting for the Gateway to accept the route",
				][0]
				"""#
			details: #"""
				import "strings"

				gateway: context.outputs.route.spec.parentRefs[0].name
				if context.outputs.route.spec.hostnames != _|_ {hostnames: strings.Join(context.outputs.route.spec.hostnames, ",")}
				"""#
		}
	}
}

template: {
	outputs: route: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "HTTPRoute"
		metadata: name: context.name
		spec: {
			parentRefs: [{
				name: parameter.gateway
				if parameter.gatewayNamespace != _|_ {namespace: parameter.gatewayNamespace}
				if parameter.listener != _|_ {sectionName: parameter.listener}
			}]
			if parameter.hostnames != _|_ {hostnames: parameter.hostnames}
			rules: [for r in parameter.rules {
				matches: [{path: {type: r.pathType, value: r.path}}]
				backendRefs: [{name: *r.service | context.name, port: r.port}]
			}]
		}
	}

	parameter: {
		// +usage=Gateway to attach to
		// +ui:label=Gateway
		// +ui:placeholder=public
		gateway: string
		// +usage=Namespace of the Gateway. Default: the component's
		// +ui:label=Gateway Namespace
		gatewayNamespace?: string
		// +usage=Listener of the Gateway to attach to, by name. Default: every listener that allows it
		// +ui:label=Listener
		listener?: string
		// +usage=Host names the route answers for, such as shop.example.com. Default: the listener's
		// +ui:label=Hostnames
		hostnames?: [...string]
		// +usage=Paths to route, each to a Service port
		// +ui:label=Rules
		// +ui:itemLabel=path
		rules: [...{
			// +usage=Request path
			// +ui:label=Path
			path: *"/" | =~"^/"
			// +usage=PathPrefix matches the path and everything under it; Exact the path alone
			// +ui:label=Path Type
			pathType: *"PathPrefix" | "Exact"
			// +usage=Port of the Service to send to
			// +ui:label=Port
			port: int & >=1 & <=65535
			// +usage=Service to send to. Default: the component's own, named after it
			// +ui:label=Service
			service?: string
		}] & [_, ...]
	}
}
