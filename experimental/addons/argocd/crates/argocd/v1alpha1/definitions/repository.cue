repository: {
	type:        "component"
	description: "A repository Argo CD may sync from: a Git repository, Helm repository or OCI registry, written as Argo CD's repository Secret with no credentials in it. Credentials come from a repo-creds Secret whose URL starts this one's."
	attributes: {
		workload: {
			definition: {
				apiVersion: "v1"
				kind:       "Secret"
			}
			type: "secrets"
		}
		status: {
			// Argo CD records nothing on the Secret: it checks the connection when an Application reads from it.
			healthPolicy: #"""
				isHealth: true
				"""#
			customStatus: #"""
				message: "Written: Argo CD connects when an Application syncs from it"
				"""#
			details: #"""
				url: parameter.url
				type: *"git" | string
				if parameter.type != _|_ {type: parameter.type}
				if parameter.project != _|_ {project: parameter.project}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: parameter.argoNamespace
			labels: "argocd.argoproj.io/secret-type": "repository"
		}
		type: "Opaque"
		stringData: {
			url:  parameter.url
			type: parameter.type
			name: *parameter.name | context.name
			if parameter.project != _|_ {project: parameter.project}
			if parameter.proxy != _|_ {proxy: parameter.proxy}
			if parameter.noProxy != _|_ {noProxy: parameter.noProxy}
			if parameter.insecure {insecure: "true"}
			if parameter.azureWorkloadIdentity {useAzureWorkloadIdentity: "true"}
		}
	}

	errs: [
		if parameter.type == "oci" && parameter.url !~ "^oci://" {"an oci repository's url starts oci://"},
		if parameter.type != "oci" && parameter.url =~ "^oci://" {"an oci:// url is type oci"},
		if parameter.type == "helm" && parameter.url !~ "^https?://" {"a helm repository's url starts https://"},
	]

	parameter: {
		// +usage=Repository URL. Credentials, if it needs any, come from a repo-creds Secret in Argo CD's namespace whose URL starts this one
		// +ui:label=URL
		// +ui:placeholder=https://github.com/my-org/my-repo
		url: =~"^(https?|oci|ssh)://.+|^git@.+"
		// +usage=What the URL serves: a Git repository, a Helm repository, or an OCI registry
		// +ui:label=Type
		type: *"git" | "helm" | "oci"
		// +usage=Name Argo CD shows for the repository. Default: the component's name
		// +ui:label=Name
		name?: string
		// +usage=Argo CD project the repository is scoped to. Without it, the repository is global, and any project whose sourceRepos match it may use it
		// +ui:label=Project
		project?: string
		// +usage=HTTP or HTTPS proxy for reaching the repository
		// +ui:advanced
		// +ui:label=Proxy
		// +ui:placeholder=http://proxy.internal:3128
		proxy?: string
		// +usage=Hosts to reach without the proxy, comma separated
		// +ui:advanced
		// +ui:label=No Proxy
		noProxy?: string
		// +usage=Skip TLS verification, and host key checks for SSH. Only for testing
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=Sign in to Azure DevOps or Azure Container Registry as Argo CD's Azure workload identity, with no credentials stored
		// +ui:advanced
		// +ui:label=Azure Workload Identity
		azureWorkloadIdentity: *false | bool
		// +usage=Namespace Argo CD runs in, where it reads repository Secrets
		// +ui:advanced
		// +ui:label=Argo CD Namespace
		argoNamespace: *"argocd" | string
	}
}
