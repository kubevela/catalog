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
		metadata: name: "partner"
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
