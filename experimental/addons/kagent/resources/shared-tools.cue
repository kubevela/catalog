package main

// A second RemoteMCPServer for the chart's tool server, which the chart's own kagent-tool-server shares with no other
// namespace. The URL is the chart's, from its release name kagent.
_sharedToolServer: {
	name: "kagent-shared-tool-server"
	type: "k8s-objects"
	// The chart installs the RemoteMCPServer CRD and the tool server.
	dependsOn: ["kagent"]
	properties: objects: [{
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "RemoteMCPServer"
		metadata: {name: "kagent-shared-tool-server", namespace: parameter.namespace}
		spec: {
			url:            "http://kagent-tools.\(parameter.namespace):8084/mcp"
			description:    "kagent's built-in tool server, shared with other namespaces"
			protocol:       "STREAMABLE_HTTP"
			timeout:        "30s"
			sseReadTimeout: "5m0s"
			allowedNamespaces: {
				from: parameter.toolServer.shareWith.from
				if parameter.toolServer.shareWith.namespaceLabels != _|_ {
					selector: matchLabels: parameter.toolServer.shareWith.namespaceLabels
				}
			}
		}
	}]
}
