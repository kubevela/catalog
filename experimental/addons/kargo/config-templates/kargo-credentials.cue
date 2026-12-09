metadata: {
	name:        "kargo-credentials"
	alias:       "Kargo Repository Credentials"
	description: "Credentials for a Git repository, an image registry or a chart repository, as the labelled Secret Kargo reads. Create it in a Project's namespace for that Project, or in kargo-shared-resources for every Project"
	sensitive:   true
	scope:       "project"
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: "kargo.akuity.io/cred-type": parameter.type
		}
		type: "Opaque"
		stringData: {
			repoURL: parameter.repoURL
			if parameter.repoURLIsRegex {repoURLIsRegex: "true"}
			username: parameter.username
			password: parameter.password
		}
	}

	parameter: {
		// +usage=What the credentials are for: git (a Git repository over https), image (an image registry) or helm (a chart repository, or an OCI registry of charts)
		// +ui:label=Type
		// +ui:optionLabel=git:Git repository
		// +ui:optionLabel=image:Image registry
		// +ui:optionLabel=helm:Chart repository
		type: *"git" | "image" | "helm"
		// +usage=The repository they are for, such as https://github.com/example/deploy.git, ghcr.io/example/shop or oci://ghcr.io/example/charts. With repoURLIsRegex, a regular expression matching every such URL
		// +ui:label=Repository URL
		repoURL: =~"."
		// +usage=Read repoURL as a regular expression, so one Secret serves every repository it matches
		// +ui:label=URL Is a Regex
		repoURLIsRegex: *false | bool
		// +usage=User name, or for a token the name the host expects with it
		// +ui:label=Username
		username: =~"."
		// +usage=Password or access token
		// +ui:label=Password
		// +ui:type=Password
		password: =~"."
	}
}
