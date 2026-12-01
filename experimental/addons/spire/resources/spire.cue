package main

_chartRepo: "https://spiffe.github.io/helm-charts-hardened/"

// The class the controller manager answers to. The definitions this addon
// ships put the same name on the resources they create, so it is fixed here
// rather than left to the chart, which derives it from the release.
_className: "vela-spire"

spireNamespace: {
	name: "spire-ns"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: parameter.namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}]
}

_crdsVersion:  "0.6.1"
_chartVersion: "0.31.1"

// The namespace component exists only when the addon creates the namespace.
_afterNamespace: [...string]
if parameter.createNamespace {
	_afterNamespace: ["spire-ns"]
}
if !parameter.createNamespace {
	_afterNamespace: []
}

_values: {
	global: spire: {
		trustDomain: parameter.trustDomain
		clusterName: parameter.clusterName
		if parameter.jwtIssuer != _|_ {
			jwtIssuer: parameter.jwtIssuer
		}
	}
	"spire-server": controllerManager: {
		className: _className
		identities: clusterSPIFFEIDs: default: enabled: parameter.defaultIdentity
	}
	"spiffe-oidc-discovery-provider": enabled: parameter.oidcDiscoveryProvider
	if parameter.tornjak.enabled {
		"spire-server": tornjak: enabled: true
		"tornjak-frontend": {
			enabled: true
			// Behind the sign-in proxy the backend is on the frontend's host.
			if parameter.tornjak.auth != _|_ {
				apiServerURL: "https://\(parameter.tornjak.auth.host)"
			}
			if parameter.tornjak.auth == _|_ {
				apiServerURL: parameter.tornjak.apiServerURL
			}
		}
	}
	if parameter.values != _|_ {
		parameter.values
	}
}

// The charts are installed by KubeVela's helmchart component, so the addon
// needs nothing but KubeVela itself.
spireCRDs: {
	name:      "spire-crds"
	type:      "helmchart"
	dependsOn: _afterNamespace
	properties: {
		chart: {
			source:  "spire-crds"
			repoURL: _chartRepo
			version: _crdsVersion
		}
		release: {
			name:      "spire-crds"
			namespace: parameter.namespace
		}
		options: createNamespace: false
	}
}

spire: {
	name: "spire"
	type: "helmchart"
	dependsOn: ["spire-crds"]
	properties: {
		chart: {
			source:  "spire"
			repoURL: _chartRepo
			version: _chartVersion
		}
		release: {
			name:      "spire"
			namespace: parameter.namespace
		}
		options: createNamespace: false
		values: _values
	}
}
