"app-project": {
	type:        "component"
	description: "An Argo CD AppProject: which repositories its Applications may sync from, which clusters and namespaces they may deploy to, and which kinds they may create."
	attributes: {
		workload: {
			definition: {
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "AppProject"
			}
			type: "appprojects.argoproj.io"
		}
		status: {
			// An AppProject has no status to wait on: Argo CD applies it as soon as it exists.
			healthPolicy: #"""
				isHealth: true
				"""#
			customStatus: #"""
				message: "Ready: Argo CD applies a project as soon as it exists"
				"""#
			details: #"""
				sourceRepos: "\(len(parameter.sourceRepos))"
				destinations: "\(len(parameter.destinations))"
				if parameter.roles != _|_ {roles: "\(len(parameter.roles))"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AppProject"
		metadata: {
			name:      context.name
			namespace: parameter.argoNamespace
		}
		spec: {
			if parameter.description != _|_ {description: parameter.description}
			sourceRepos: parameter.sourceRepos
			destinations: [for d in parameter.destinations {
				namespace: d.namespace
				if d.name != _|_ {name: d.name}
				if d.server != _|_ {server: d.server}
			}]
			if parameter.sourceNamespaces != _|_ {sourceNamespaces: parameter.sourceNamespaces}
			if parameter.clusterResourceAllow != _|_ {clusterResourceWhitelist: parameter.clusterResourceAllow}
			if parameter.clusterResourceDeny != _|_ {clusterResourceBlacklist: parameter.clusterResourceDeny}
			if parameter.namespaceResourceAllow != _|_ {namespaceResourceWhitelist: parameter.namespaceResourceAllow}
			if parameter.namespaceResourceDeny != _|_ {namespaceResourceBlacklist: parameter.namespaceResourceDeny}
			if parameter.roles != _|_ {
				roles: [for r in parameter.roles {
					name: r.name
					if r.description != _|_ {description: r.description}
					if r.policies != _|_ {policies: r.policies}
					if r.groups != _|_ {groups: r.groups}
				}]
			}
		}
	}

	errs: [
		for d in parameter.destinations if d.name == _|_ && d.server == _|_ {"destination for namespace \(d.namespace): give a server or a cluster name"},
		for d in parameter.destinations if d.name != _|_ && d.server != _|_ {"destination for namespace \(d.namespace): give a server or a cluster name, not both"},
	]

	parameter: {
		// +usage=What the project is for, shown in Argo CD
		// +ui:label=Description
		description?: string
		// +usage=Repositories the project's Applications may sync from. Wildcards work: * allows any
		// +ui:label=Source Repositories
		// +ui:placeholder=https://github.com/my-org/*
		sourceRepos: [...string] & [_, ...]
		// +usage=Clusters and namespaces the project's Applications may deploy to
		// +ui:label=Destinations
		// +ui:itemLabel=namespace
		destinations: [...{
			// +usage=Namespace, or a pattern such as team-a-*. * allows any
			// +ui:label=Namespace
			// +ui:placeholder=team-a-*
			namespace: string
			// +usage=Cluster API server, or *. Give this or name
			// +ui:label=Server
			// +ui:placeholder=https://kubernetes.default.svc
			server?: string
			// +usage=Cluster as Argo CD names it, or *. Give this or server
			// +ui:label=Cluster Name
			name?: string
		}] & [_, ...]
		// +usage=Kinds without a namespace (CRDs, ClusterRoles, Namespaces) the project's Applications may create. Without it they may create none
		// +ui:advanced
		// +ui:section=Resource Kinds
		// +ui:label=Cluster Kinds Allowed
		// +ui:itemLabel=kind
		clusterResourceAllow?: [...{
			// +usage=API group, empty for the core group. * matches any
			// +ui:label=Group
			group: *"*" | string
			// +usage=Kind. * matches any
			// +ui:label=Kind
			kind: *"*" | string
		}]
		// +usage=Kinds without a namespace the project's Applications may not create, even when allowed above
		// +ui:advanced
		// +ui:section=Resource Kinds
		// +ui:label=Cluster Kinds Denied
		// +ui:itemLabel=kind
		clusterResourceDeny?: [...{
			// +usage=API group, empty for the core group. * matches any
			// +ui:label=Group
			group: *"*" | string
			// +usage=Kind. * matches any
			// +ui:label=Kind
			kind: *"*" | string
		}]
		// +usage=Namespaced kinds the project's Applications may create. Without it they may create any
		// +ui:advanced
		// +ui:section=Resource Kinds
		// +ui:label=Namespaced Kinds Allowed
		// +ui:itemLabel=kind
		namespaceResourceAllow?: [...{
			// +usage=API group, empty for the core group. * matches any
			// +ui:label=Group
			group: *"*" | string
			// +usage=Kind. * matches any
			// +ui:label=Kind
			kind: *"*" | string
		}]
		// +usage=Namespaced kinds the project's Applications may not create
		// +ui:advanced
		// +ui:section=Resource Kinds
		// +ui:label=Namespaced Kinds Denied
		// +ui:itemLabel=kind
		namespaceResourceDeny?: [...{
			// +usage=API group, empty for the core group. * matches any
			// +ui:label=Group
			group: *"*" | string
			// +usage=Kind. * matches any
			// +ui:label=Kind
			kind: *"*" | string
		}]
		// +usage=Roles in the project, for Argo CD's RBAC: what each may do, and which SSO groups hold it
		// +ui:advanced
		// +ui:label=Roles
		// +ui:rowKey=name
		// +ui:itemLabel=name
		roles?: [...{
			// +usage=Role name, unique in the project
			// +ui:label=Name
			// +ui:placeholder=deployer
			name: string
			// +usage=What the role is for
			// +ui:label=Description
			description?: string
			// +usage=Argo CD RBAC policy lines for the role, such as p, proj:team-a:deployer, applications, sync, team-a/*, allow
			// +ui:label=Policies
			// +ui:placeholder=p, proj:team-a:deployer, applications, sync, team-a/*, allow
			policies?: [...string]
			// +usage=SSO groups that hold the role
			// +ui:label=Groups
			groups?: [...string]
		}]
		// +usage=Namespaces besides Argo CD's own where the project's Applications may live. Argo CD must be set to watch them too
		// +ui:advanced
		// +ui:label=Application Namespaces
		sourceNamespaces?: [...string]
		// +usage=Namespace Argo CD watches for projects, where this one is written
		// +ui:advanced
		// +ui:label=Argo CD Namespace
		argoNamespace: *"argocd" | string
	}
}
