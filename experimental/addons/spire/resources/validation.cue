package main

import (
	"list"
	"strings"
)

// Every check that takes more than one parameter is here, so that a
// combination that cannot work is refused when the addon is enabled, with
// its reason, and not found out from pods that do not start. What a single
// parameter may be is said where it is declared, in parameter.cue.
//
// Each check is a sentence and whether it holds. The ones that do not hold
// are joined and looked up in a struct that has no fields, which fails the
// render with those sentences as the missing field's name.

_tornjakAuthGiven: parameter.tornjak.auth != _|_

// Namespaces whose Pod Security level the addon must not set.
_reservedNamespaces: ["default", "kube-system", "kube-public", "kube-node-lease", "vela-system"]

// Who may sign in to Tornjak, with a list left empty counting as not given.
_signInDomains: *parameter.tornjak.auth.emailDomains | []
_signInGroups:  *parameter.tornjak.auth.allowedGroups | []

// The trust domains federated with. A set keyed by them has fewer members
// than the list when one is named twice.
_federatedDomains: [for _, f in parameter.federation {f.trustDomain}]
_federatedDomainSet: {for d in _federatedDomains {"\(d)": true}}

// The chart's parts, each of which can be given a namespace of its own.
_subcharts: ["spire-server", "spire-agent", "spiffe-csi-driver", "spiffe-oidc-discovery-provider", "tornjak-frontend"]
_valuesGiven: *parameter.values | {}

// Replicas the addon cannot count: from a Secret, or set by an autoscaler.
_autoscaling:      *parameter.values["spire-server"].autoscaling.enabled | false
_replicasUnknown:  parameter.valuesFrom != _|_ || _autoscaling

// The database the server is given in values; the chart's own is sqlite3.
_databaseType: *parameter.values["spire-server"].dataStore.sql.databaseType | "sqlite3"

_checks: [string]: bool
_checks: {
	"namespace cannot be one Kubernetes or KubeVela owns (\(strings.Join(_reservedNamespaces, ", "))): the addon sets the Pod Security level of the namespace it is given": !list.Contains(_reservedNamespaces, parameter.namespace)

	"serverNamespace cannot be one Kubernetes or KubeVela owns (\(strings.Join(_reservedNamespaces, ", "))): the addon sets the Pod Security level of the namespace it is given": !list.Contains(_reservedNamespaces, parameter.serverNamespace)

	"tornjak.auth is set but tornjak.enabled is not: the sign-in is for Tornjak, which is not installed": !_tornjakAuthGiven || parameter.tornjak.enabled

	if _tornjakAuth {
		"tornjak.apiServerURL is not used with tornjak.auth: behind the sign-in the backend is served on tornjak.auth.host": parameter.tornjak.apiServerURL == "http://localhost:10000"

		"tornjak.auth needs emailDomains or allowedGroups to name who may sign in: everyone who signs in gets all of Tornjak, and an empty list names nobody": len(_signInDomains)+len(_signInGroups) > 0
	}

	for name, f in parameter.federation {
		"federation.\(name): the https_spiffe profile needs endpointSPIFFEID, the ID the bundle endpoint presents": f.profile != "https_spiffe" || f.endpointSPIFFEID != _|_

		"federation.\(name): endpointSPIFFEID is not used with the https_web profile, where a public certificate verifies the endpoint": f.profile != "https_web" || f.endpointSPIFFEID == _|_

		"federation.\(name): trustDomain is this cluster's own trust domain": f.trustDomain != parameter.trustDomain
	}

	for sub in _subcharts {
		"values.\(sub).namespaceOverride is not allowed: the namespaces are namespace and serverNamespace, which the addon creates and its NetworkPolicy and Pod Security levels go with": _valuesGiven[sub].namespaceOverride == _|_
	}

	"values.spire-agent.server.namespaceOverride is not allowed: the agents find the server in serverNamespace": _valuesGiven["spire-agent"].server.namespaceOverride == _|_

	"restartOnUpgrade has to be set, true or false, with valuesFrom or with values.spire-server.autoscaling: the addon cannot see how many server replicas they give, and restarting several at once stops them all": !_replicasUnknown || parameter.restartOnUpgrade != _|_

	for k, v in _labels {
		"labels.\(k): '\(v)' is not a value Kubernetes accepts for a label: up to 63 letters, digits, hyphens, underscores and dots, beginning and ending with a letter or a digit": v =~ "^([A-Za-z0-9]([-A-Za-z0-9_.]{0,61}[A-Za-z0-9])?)?$"
	}

	for chart in ["spire", "crds"] {
		"postRender.\(chart).cue cannot be given with labels or annotations, which are put on with a template of the addon's own: put them in your template, or patch with postRender.\(chart).kustomize": !_stamps || _postRenderGiven[chart].cue == _|_
	}

	"federation: each trust domain can be federated with once": len(_federatedDomainSet) == len(_federatedDomains)

	"values.spire-server.replicaCount is above 1 with the server's embedded database, which the replicas would each have their own copy of: give them one database with values.spire-server.dataStore.sql.databaseType": _replicas == 1 || _databaseType != "sqlite3"
}

_failedChecks: [for sentence, holds in _checks if !holds {sentence}]

// Has no fields.
_invalidParameters: {}

if len(_failedChecks) > 0 {
	output: _invalidParameters[strings.Join(_failedChecks, " | ")]
}
