// A stand-in for the argocd addon's argocd/v1alpha1/application, which this addon does not ship: an Argo CD
// Application, for testing the authorized-stage trait against.
"argocd-application": {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "argoproj.io/v1alpha1", kind: "Application"}
		type: "applications.argoproj.io"
	}
}

template: {
	output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "Application"
		metadata: {name: context.name, namespace: "argocd"}
		spec: {
			project: "default"
			source: {repoURL: parameter.repoURL, path: parameter.path, targetRevision: "HEAD"}
			destination: {server: "https://kubernetes.default.svc", namespace: context.namespace}
		}
	}
	parameter: {
		repoURL: string
		path:    string
	}
}
