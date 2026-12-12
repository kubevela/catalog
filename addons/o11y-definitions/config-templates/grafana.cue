metadata: {
	name:        "grafana"
	alias:       "Grafana"
	description: "Config the grafana server connectors"
	sensitive:   false
	scope:       "system"
}

template: {
	outputs: {
		"grafana": {
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {
				// prism only reads registrations named grafana.<instance>.
				name: "grafana.\(context.name)"
				annotations: {
					"o11y.oam.dev/grafana-endpoint": parameter.endpoint
				}
			}
			type: "Opaque"
			stringData: {
				if parameter.auth != _|_ {
					if parameter.auth.username != _|_ && parameter.auth.password != _|_ {
						username: parameter.auth.username
						password: parameter.auth.password
					}
					if parameter.auth.token != _|_ {
						token: parameter.auth.token
					}
				}
			}
		}
	}
	parameter: {
		// +usage=The endpoint of the grafana instance.
		endpoint: string
		// +usage=the Auth config for the Grafana
		auth?: {
			// +usage=The username for access grafana
			username?: string
			// +usage=The password for access grafana
			password?: string
			// +usage=The usage for access grafana
			token?: string
		}
	}
}
