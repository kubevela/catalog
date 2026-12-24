import "encoding/yaml"

application: {
	type:        "component"
	description: "An Argo CD Application: a Helm chart, or a directory of manifests in Git, that Argo CD syncs into a namespace and keeps there."
	attributes: {
		workload: {
			definition: {
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Application"
			}
			type: "applications.argoproj.io"
		}
		status: {
			healthPolicy: #"""
				_health: *context.output.status.health.status | ""
				_sync: *context.output.status.sync.status | ""
				isHealth: _health == "Healthy" && _sync == "Synced"
				"""#
			customStatus: #"""
				_health: *context.output.status.health.status | ""
				_sync: *context.output.status.sync.status | ""
				_operation: *context.output.status.operationState | {}
				_conditions: *context.output.status.conditions | []
				message: [
					for c in _conditions if c.message != _|_ {"\(c.type): \(c.message)"},
					if _operation.phase != _|_ if _operation.phase != "Succeeded" if _operation.message != _|_ {"Sync \(_operation.phase): \(_operation.message)"},
					if _health != "" && _sync != "" {"\(_sync), \(_health)"},
					"Waiting for Argo CD",
				][0]
				"""#
			details: #"""
				if context.output.status.sync.status != _|_ {sync: context.output.status.sync.status}
				if context.output.status.health.status != _|_ {health: context.output.status.health.status}
				if context.output.status.sync.revision != _|_ {revision: context.output.status.sync.revision}
				if context.output.status.operationState.phase != _|_ {lastSync: context.output.status.operationState.phase}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "Application"
		metadata: {
			name:      context.name
			namespace: parameter.argoNamespace
			// Deleting the Application deletes what Argo CD applied for it.
			if parameter.cascade {finalizers: ["resources-finalizer.argocd.argoproj.io"]}
		}
		spec: {
			project: parameter.project
			source: {
				// Argo CD reads an oci:// repoURL as the chart itself.
				if parameter.chart != _|_ if parameter.repoURL =~ "^oci://" {
					repoURL: "\(parameter.repoURL)/\(parameter.chart)"
					path:    "."
				}
				if parameter.chart != _|_ if parameter.repoURL !~ "^oci://" {
					repoURL: parameter.repoURL
					chart:   parameter.chart
				}
				if parameter.path != _|_ {
					repoURL: parameter.repoURL
					path:    parameter.path
				}
				targetRevision: parameter.targetRevision
				if parameter.helm != _|_ {
					helm: {
						if parameter.helm.releaseName != _|_ {releaseName: parameter.helm.releaseName}

						// A YAML string: valuesObject needs Argo CD 2.6, and this works on every version.
						if parameter.helm.values != _|_ {values: yaml.Marshal(parameter.helm.values)}
						if parameter.helm.valueFiles != _|_ {valueFiles: parameter.helm.valueFiles}
					}
				}
			}
			destination: {
				namespace: *parameter.destination.namespace | context.namespace
				if parameter.destination.name != _|_ {name: parameter.destination.name}
				if parameter.destination.name == _|_ {server: parameter.destination.server}
			}
			syncPolicy: {
				if parameter.autoSync {automated: {prune: parameter.prune, selfHeal: parameter.selfHeal}}
				syncOptions: [
					if parameter.createNamespace {"CreateNamespace=true"},
					if parameter.serverSideApply {"ServerSideApply=true"},
				]
			}
		}
	}

	errs: [
		if parameter.chart != _|_ && parameter.path != _|_ {"give a chart or a path, not both"},
		if parameter.chart == _|_ && parameter.path == _|_ {"give a chart, from a Helm repository or OCI registry, or a path in a Git repository"},
		if parameter.path != _|_ if parameter.repoURL =~ "^oci://" {"path is a directory in a Git repository: an oci:// repoURL takes a chart"},
		if parameter.destination.name != _|_ && parameter.destination.server != "https://kubernetes.default.svc" {"give the destination cluster's name or its server, not both"},
	]

	parameter: {
		// +usage=Git repository, Helm repository (https://) or OCI registry (oci://) to sync from
		// +ui:label=Repository URL
		// +ui:placeholder=https://github.com/argoproj/argocd-example-apps
		repoURL: =~"^(https?|oci|ssh)://.+|^git@.+"
		// +usage=Chart name, from a Helm repository or OCI registry
		// +ui:label=Chart
		// +ui:placeholder=podinfo
		chart?: string
		// +usage=Directory of manifests, a Kustomization or a chart in the Git repository
		// +ui:label=Path
		// +ui:placeholder=guestbook
		path?: string
		// +usage=Chart version, or the Git branch, tag or commit to sync. A chart version may be a range, such as 6.*
		// +ui:label=Target Revision
		targetRevision: *"HEAD" | string
		// +usage=Helm options, for a chart from any source
		// +ui:label=Helm
		helm?: {
			// +usage=Helm release name. Default: the component's name
			// +ui:label=Release Name
			releaseName?: string
			// +usage=Chart values, as YAML
			// +ui:label=Values
			// +ui:type=YAML
			values?: {...}
			// +usage=Values files in the source, applied in order before values
			// +ui:label=Value Files
			valueFiles?: [...string]
		}
		// +usage=Where Argo CD applies what it syncs
		// +ui:label=Destination
		destination: {
			// +usage=Namespace to apply into. Default: the component's
			// +ui:label=Namespace
			namespace?: string
			// +usage=Cluster as Argo CD names it, instead of server
			// +ui:label=Cluster Name
			name?: string
			// +usage=Cluster API server. Default: the cluster Argo CD runs in
			// +ui:label=Server
			server: *"https://kubernetes.default.svc" | string
		}
		// +usage=Argo CD project the Application belongs to
		// +ui:label=Project
		project: *"default" | string
		// +usage=Sync on every change, rather than only when asked
		// +ui:label=Auto Sync
		autoSync: *true | bool
		// +usage=With autoSync, delete what leaves the source
		// +ui:label=Prune
		prune: *true | bool
		// +usage=With autoSync, undo changes made in the cluster
		// +ui:label=Self Heal
		selfHeal: *true | bool
		// +usage=Create the destination namespace if it is missing
		// +ui:label=Create Namespace
		createNamespace: *true | bool
		// +usage=Apply with server-side apply, for large objects such as CRDs
		// +ui:advanced
		// +ui:label=Server-Side Apply
		serverSideApply: *false | bool
		// +usage=Delete what Argo CD applied when the component is removed. Without it, what was applied stays
		// +ui:advanced
		// +ui:label=Cascade
		cascade: *true | bool
		// +usage=Namespace Argo CD watches for Applications, where this one is written
		// +ui:advanced
		// +ui:label=Argo CD Namespace
		argoNamespace: *"argocd" | string
	}
}
