metadata: {
	name:        "datadog-credentials"
	alias:       "Datadog Credentials"
	description: "A Datadog site and the API key, with an optional application key, that the datadog addon's workflow steps and sources call Datadog's API with. The keys go to a Secret, only ever read into request headers; the site goes to a ConfigMap beside it."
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
		}
		type: "Opaque"
		stringData: {
			"api-key": parameter.apiKey
			if parameter.appKey != _|_ {"app-key": parameter.appKey}
		}
	}

	// What the steps read without reading the Secret: the site, and whether there is an application key.
	outputs: site: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "\(context.name)-site"
			namespace: context.namespace
		}
		data: {
			site:      parameter.site
			hasAppKey: "\(parameter.appKey != _|_)"
		}
	}

	parameter: {
		// +usage=The Datadog site the organization is on, from the address its pages are at
		// +ui:label=Site
		// +ui:optionLabel=datadoghq.com:US1 (datadoghq.com)
		// +ui:optionLabel=us3.datadoghq.com:US3 (us3.datadoghq.com)
		// +ui:optionLabel=us5.datadoghq.com:US5 (us5.datadoghq.com)
		// +ui:optionLabel=ap1.datadoghq.com:AP1 (ap1.datadoghq.com)
		// +ui:optionLabel=ap2.datadoghq.com:AP2 (ap2.datadoghq.com)
		// +ui:optionLabel=uk1.datadoghq.com:UK1 (uk1.datadoghq.com)
		// +ui:optionLabel=datadoghq.eu:EU1 (datadoghq.eu)
		// +ui:optionLabel=ddog-gov.com:US1-FED (ddog-gov.com)
		// +ui:optionLabel=us2.ddog-gov.com:US2-FED (us2.ddog-gov.com)
		site: *"datadoghq.com" | "us3.datadoghq.com" | "us5.datadoghq.com" | "ap1.datadoghq.com" | "ap2.datadoghq.com" | "uk1.datadoghq.com" | "datadoghq.eu" | "ddog-gov.com" | "us2.ddog-gov.com"
		// +usage=An API key, from Organization Settings, API Keys. Enough for deployment on its own
		// +ui:label=API Key
		// +ui:type=Password
		apiKey: =~"\\S"
		// +usage=An application key, from Organization Settings, Application Keys, scoped as the addon's guide lists. Every step but deployment needs one, as does catalog-entity
		// +ui:label=Application Key
		// +ui:type=Password
		appKey?: =~"\\S"
	}
}
