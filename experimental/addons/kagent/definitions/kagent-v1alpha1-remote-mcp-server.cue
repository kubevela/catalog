"kagent-v1alpha1-remote-mcp-server": {
	type:        "component"
	description: "An MCP server kagent agents reach over HTTP, running anywhere: a RemoteMCPServer, with any headers it needs read from Secrets or ConfigMaps."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-remote-mcp-server"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "remote-mcp-server"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_accepted: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Accepted" {c}]
				isHealth: len([for c in _accepted if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_accepted: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Accepted" {c}]
				_tools: *context.output.status.discoveredTools | []
				message: [
					for c in _accepted if c.status == "True" {"Accepted: \(len(_tools)) tools"},
					for c in _accepted if c.message != _|_ if c.message != "" {c.message},
					for c in _accepted if c.reason != _|_ {c.reason},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				import "strings"
				url: context.output.spec.url
				if context.output.status.discoveredTools != _|_ {
					tools: strings.Join([for t in context.output.status.discoveredTools {t.name}], ", ")
				}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.headers != _|_ for h in parameter.headers if len([for k in ["fromSecret", "fromConfigMap"] if h[k] != _|_ {k}]) != 1 {
			"header \(h.name) takes its value from exactly one of fromSecret or fromConfigMap"
		},
		if parameter.tls != _|_ if parameter.url =~ "^http://" {"tls applies to an https url"},
		if parameter.shareWith != _|_ if parameter.shareWith.from == "Selector" && parameter.shareWith.namespaceLabels == _|_ {
			"shareWith from Selector needs namespaceLabels, the labels a namespace must carry"
		},
		if parameter.shareWith != _|_ if parameter.shareWith.from == "All" && parameter.shareWith.namespaceLabels != _|_ {
			"shareWith from All shares with every namespace: drop namespaceLabels"
		},
	]

	output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "RemoteMCPServer"
		metadata: name: context.name
		spec: {
			url:         parameter.url
			description: parameter.description
			protocol:    parameter.protocol
			timeout:     parameter.timeout
			if parameter.sseReadTimeout != _|_ {sseReadTimeout: parameter.sseReadTimeout}
			if parameter.headers != _|_ {
				headersFrom: [for h in parameter.headers {
					name: h.name
					if h.fromSecret != _|_ {valueFrom: {type: "Secret", name: h.fromSecret.name, key: h.fromSecret.key}}
					if h.fromConfigMap != _|_ {valueFrom: {type: "ConfigMap", name: h.fromConfigMap.name, key: h.fromConfigMap.key}}
				}]
			}
			if parameter.shareWith != _|_ {
				allowedNamespaces: {
					from: parameter.shareWith.from
					if parameter.shareWith.namespaceLabels != _|_ {selector: matchLabels: parameter.shareWith.namespaceLabels}
				}
			}
			if parameter.tls != _|_ {tls: parameter.tls}
		}
	}

	#Duration: string & =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
	#KeyRef: {
		// +usage=Name of the object, in this namespace
		// +ui:label=Name
		name: string
		// +usage=Key holding the value
		// +ui:label=Key
		key: string
	}

	parameter: {
		// +usage=URL of the server's MCP endpoint
		// +ui:label=URL
		// +ui:placeholder=https://mcp.example.com/mcp
		url: string & =~"^https?://"
		// +usage=What the server offers. Agents read it when choosing a tool
		// +ui:label=Description
		description: string
		// +usage=STREAMABLE_HTTP, or SSE for an older server
		// +ui:label=Protocol
		protocol: *"STREAMABLE_HTTP" | "SSE"
		// +usage=Headers sent with each call, such as Authorization, each read from a Secret or ConfigMap in this namespace
		// +ui:label=Headers
		// +ui:rowKey=name
		headers?: [...close({
			// +usage=Header name
			// +ui:label=Name
			name: string
			// +usage=Secret key holding the value
			// +ui:label=From Secret
			fromSecret?: #KeyRef
			// +usage=ConfigMap key holding the value
			// +ui:label=From ConfigMap
			fromConfigMap?: #KeyRef
		})]
		// +usage=How long a call may take, such as 30s or 2m
		// +ui:advanced
		// +ui:label=Timeout
		timeout: *"30s" | #Duration
		// +usage=How long an SSE stream may sit idle, such as 5m
		// +ui:advanced
		// +ui:label=SSE Read Timeout
		sseReadTimeout?: #Duration
		// +usage=Let agents in other namespaces use this server. Default: this namespace alone
		// +ui:advanced
		// +ui:label=Share With
		shareWith?: {
			// +usage=Selector shares it with namespaces carrying namespaceLabels; All with every namespace
			// +ui:label=From
			from: *"Selector" | "All"
			// +usage=Labels a namespace must carry, with from Selector
			// +ui:label=Namespace Labels
			namespaceLabels?: [string]: string
		}
		// +usage=TLS to the server, with an https url
		// +ui:advanced
		// +ui:label=TLS
		tls?: {
			// +usage=Skip verifying the server's certificate, for a self-signed server in development
			// +ui:label=Disable Verify
			disableVerify: *false | bool
		}
	}
}
