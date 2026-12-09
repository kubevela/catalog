metadata: {
	name:        "gitea-admin"
	alias:       "Gitea Admin Account"
	description: "The Gitea admin account's username and password, as the Secret the gitea addon's adminSecret names. Create it in vela-system, and the addon copies it into gitea"
	sensitive:   true
	scope:       "system"
}

template: {
	// The chart reads these two keys into Gitea's environment.
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: {
			username: parameter.username
			password: parameter.password
		}
	}

	parameter: {
		// +usage=The admin's username. Gitea reserves some names, admin among them
		// +ui:label=Username
		username: *"gitea_admin" | =~"^[A-Za-z0-9_.-]{1,40}$"
		// +usage=The admin's password, 8 characters or more. Generate makes one in the browser
		// +ui:label=Password
		// +ui:type=Password
		// +ui:generate=password
		password: =~"^.{8,}$"
	}
}
