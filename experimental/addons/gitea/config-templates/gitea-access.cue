metadata: {
	name:        "gitea-access"
	alias:       "Gitea Access Token"
	description: "A Gitea URL and an access token for it, which the gitea/v1alpha1 workflow steps authenticate with. Create it in the namespace of the Applications that use it"
	sensitive:   false
	scope:       "project"
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: {
			url:      parameter.url
			username: parameter.username
			token:    parameter.token
			// The steps send this header from the Secret, so the token never enters a step.
			authorization: "token \(parameter.token)"
		}
	}

	parameter: {
		// +usage=Gitea's URL, as the KubeVela controller reaches it
		// +ui:label=URL
		// +ui:placeholder=http://gitea-http.gitea.svc.cluster.local:3000
		url: *"http://gitea-http.gitea.svc.cluster.local:3000" | =~"^https?://[^\\s]+$"
		// +usage=The user the token belongs to
		// +ui:label=Username
		username: =~"^[A-Za-z0-9_.-]{1,40}$"
		// +usage=An access token for that user, with write:repository, plus write:organization to make organisations, or write:admin to make repositories for other users
		// +ui:label=Token
		// +ui:type=Password
		token: =~"^[^\\s]+$"
	}
}
