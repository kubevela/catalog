import "vela/test"

_partner: {
	definition: "../definitions/spire-federation"
	context: {name: "partner", appName: "identity", namespace: "prod"}
	parameter: {
		trustDomain:       "partner.example"
		bundleEndpointURL: "https://spire.partner.example:8443"
		...
	}
}

"federation: https_spiffe carries the endpoint's ID and the first bundle": test.#ComponentRender & _partner & {
	parameter: {
		endpointSPIFFEID:  "spiffe://partner.example/spire/server"
		trustDomainBundle: "{\"keys\":[]}"
	}
	expect: output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		metadata: name: "prod.identity.partner"
		spec: {
			className:         "vela-spire"
			trustDomain:       "partner.example"
			bundleEndpointURL: "https://spire.partner.example:8443"
			bundleEndpointProfile: {
				type:             "https_spiffe"
				endpointSPIFFEID: "spiffe://partner.example/spire/server"
			}
			trustDomainBundle: "{\"keys\":[]}"
		}
	}
}

"federation: https_web needs neither": test.#ComponentRender & _partner & {
	parameter: profile: "https_web"
	expect: output: spec: {
		bundleEndpointProfile: {
			type:              "https_web"
			endpointSPIFFEID?: _|_
		}
		trustDomainBundle?: _|_
	}
}

"federation: rejects an unknown profile": test.#ComponentRender & _partner & {
	parameter: profile: "http"
	expect: error: =~"profile"
}

"federation: https_spiffe without the endpoint's ID is rejected": test.#ComponentRender & _partner & {
	expect: error: =~"endpointSPIFFEID"
}

"federation: the bundle endpoint has to be HTTPS": test.#ComponentRender & {
	definition: _partner.definition
	context:    _partner.context
	parameter: {
		trustDomain:       "partner.example"
		profile:           "https_web"
		bundleEndpointURL: "http://spire.partner.example/bundle"
	}
	expect: error: =~"bundleEndpointURL"
}

"federation: applications with a component of the same name get separate resources": test.#ComponentRender & {
	definition: _partner.definition
	context: {name: "partner", appName: "other", namespace: "prod"}
	parameter: {
		trustDomain:       "partner.example"
		profile:           "https_web"
		bundleEndpointURL: "https://spire.partner.example:8443"
	}
	expect: output: metadata: name: "prod.other.partner"
}
