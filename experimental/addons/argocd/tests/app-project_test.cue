import "vela/test"

_project: {
	definition: "../crates/argocd/v1alpha1/definitions/app-project"
	context: {name: "team-a", namespace: "apps"}
}

_minimal: {
	sourceRepos: ["https://github.com/my-org/*"]
	destinations: [{namespace: "team-a-*", server: "https://kubernetes.default.svc"}]
}

"one repository pattern and one destination, nothing else": test.#ComponentRender & _project & {
	parameter: _minimal
	expect: output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AppProject"
		metadata: {name: "team-a", namespace: "argocd"}
		spec: {
			sourceRepos: ["https://github.com/my-org/*"]
			destinations: [{namespace: "team-a-*", server: "https://kubernetes.default.svc", name?: _|_}]
			description?:                _|_
			sourceNamespaces?:           _|_
			clusterResourceWhitelist?:   _|_
			clusterResourceBlacklist?:   _|_
			namespaceResourceWhitelist?: _|_
			namespaceResourceBlacklist?: _|_
			roles?:                      _|_
		}
	}
}

"kinds allowed and denied, roles and application namespaces": test.#ComponentRender & _project & {
	parameter: {
		sourceRepos: _minimal.sourceRepos
		description: "Team A's services"
		destinations: [{namespace: "team-a-*", server: "https://kubernetes.default.svc"}, {namespace: "*", name: "edge"}]
		clusterResourceAllow: [{group: "", kind: "Namespace"}]
		clusterResourceDeny: [{group: "rbac.authorization.k8s.io"}]
		namespaceResourceAllow: [{kind: "Deployment", group: "apps"}]
		namespaceResourceDeny: [{group: "", kind: "ResourceQuota"}]
		roles: [{name: "deployer", policies: ["p, proj:team-a:deployer, applications, sync, team-a/*, allow"], groups: ["team-a"]}]
		sourceNamespaces: ["team-a"]
		argoNamespace:    "argo"
	}
	expect: output: {
		metadata: namespace: "argo"
		spec: {
			description: "Team A's services"
			destinations: [{namespace: "team-a-*", server: "https://kubernetes.default.svc"}, {namespace: "*", name: "edge", server?: _|_}]
			clusterResourceWhitelist: [{group: "", kind: "Namespace"}]
			clusterResourceBlacklist: [{group: "rbac.authorization.k8s.io", kind: "*"}]
			namespaceResourceWhitelist: [{group: "apps", kind: "Deployment"}]
			namespaceResourceBlacklist: [{group: "", kind: "ResourceQuota"}]
			roles: [{name: "deployer", policies: ["p, proj:team-a:deployer, applications, sync, team-a/*, allow"], groups: ["team-a"], description?: _|_}]
			sourceNamespaces: ["team-a"]
		}
	}
}

"refuses a destination with neither server nor name": test.#ComponentRender & _project & {
	parameter: {sourceRepos: _minimal.sourceRepos, destinations: [{namespace: "web"}]}
	expect: error: =~"destination for namespace web: give a server or a cluster name"
}

"refuses a destination with both server and name": test.#ComponentRender & _project & {
	parameter: {sourceRepos: _minimal.sourceRepos, destinations: [{namespace: "web", server: "https://kubernetes.default.svc", name: "in-cluster"}]}
	expect: error: =~"destination for namespace web: give a server or a cluster name, not both"
}

"refuses no source repositories": test.#ComponentRender & _project & {
	parameter: {sourceRepos: [], destinations: _minimal.destinations}
	expect: error: =~"sourceRepos"
}

"refuses no destinations": test.#ComponentRender & _project & {
	parameter: {sourceRepos: _minimal.sourceRepos, destinations: []}
	expect: error: =~"destinations"
}

"healthy once it exists, with what it allows": test.#ComponentStatus & _project & {
	parameter: _minimal & {roles: [{name: "deployer"}]}
	observed: output: {}
	expect: {
		healthy: true
		message: "Ready: Argo CD applies a project as soon as it exists"
		details: {sourceRepos: "1", destinations: "1", roles: "1"}
	}
}
