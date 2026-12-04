package main

kagentNamespace: {
	name: "kagent-namespace"
	type: "k8s-objects"
	dependsOn: []
	properties: {
		objects: [
			{
				apiVersion: "v1"
				kind: "Namespace"
				metadata: {
					labels: {
						"ate.dev/api-access": "true"
						"ate.dev/database-access": "true"
					}
					name: "kagent"
				}
			},
		]
	}
}
