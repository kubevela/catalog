package main

namespaces: {
	name: "namespaces"
	type: "k8s-objects"
	dependsOn: []
	properties: {
		objects: [
			{
				apiVersion: "v1"
				kind: "Namespace"
				metadata: {
					name: "ate-system"
				}
			},
			{
				apiVersion: "v1"
				kind: "Namespace"
				metadata: {
					name: "podcertificate-controller-system"
				}
			},
		]
	}
}
