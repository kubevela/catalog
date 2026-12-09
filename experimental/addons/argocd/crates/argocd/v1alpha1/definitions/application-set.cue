import "encoding/yaml"

"application-set": {
	type:        "component"
	description: "An Argo CD ApplicationSet: one Argo CD Application per item its generators yield, such as each directory in a Git repository or each cluster with a label, all from one template."
	attributes: {
		workload: {
			definition: {
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "ApplicationSet"
			}
			type: "applicationsets.argoproj.io"
		}
		status: {
			// As Argo CD rates an ApplicationSet: an error or a rollout in progress before ResourcesUpToDate, which means
			// the Applications match the template, not that they synced. Their health is recorded only with progressive
			// syncs, and then a Degraded one counts against it.
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_resources: *context.output.status.resources | []
				_true: [for c in _conditions if c.status == "True" {c.type}]
				_degraded: [for r in _resources if r.health.status != _|_ if r.health.status == "Degraded" {r.name}]
				isHealth: len([for t in _true if t == "ErrorOccurred" || t == "RolloutProgressing" {t}]) == 0 && len([for t in _true if t == "ResourcesUpToDate" {t}]) > 0 && len(_degraded) == 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_resources: *context.output.status.resources | []
				_count: *context.output.status.resourcesCount | len(_resources)
				message: [
					for c in _conditions if c.type == "ErrorOccurred" && c.status == "True" if c.message != _|_ {"ErrorOccurred: \(c.message)"},
					for c in _conditions if c.type == "RolloutProgressing" && c.status == "True" if c.message != _|_ {"RolloutProgressing: \(c.message)"},
					for c in _conditions if c.type == "ResourcesUpToDate" && c.status == "True" {"\(_count) Applications generated"},
					"Waiting for Argo CD",
				][0]
				"""#
			details: #"""
				$resources: *context.output.status.resources | []
				applications: "\(*context.output.status.resourcesCount | len($resources))"
				if context.output.status.health.status != _|_ {health: context.output.status.health.status}
				$unhealthy: [for r in $resources if r.health.status != _|_ if r.health.status != "Healthy" {r.name}]
				if len($unhealthy) > 0 {notHealthy: "\(len($unhealthy))"}
				"""#
		}
	}
}

template: {
	// A generator that yields parameters by itself: everything but matrix.
	#Leaf: {
		// +usage=A fixed list: one Application per element
		// +ui:label=List
		list?: {
			// +usage=The elements, each a set of parameters the template reads, such as cluster: edge and url: https://10.0.0.1:6443
			// +ui:label=Elements
			elements: [...{[string]: string}] & [_, ...]
		}
		// +usage=A Git repository: one Application per directory, or per parameters file, that matches
		// +ui:label=Git
		git?: {
			// +usage=Git repository to read
			// +ui:label=Repository URL
			// +ui:placeholder=https://github.com/argoproj/argocd-example-apps
			repoURL: =~"^(https?|ssh)://.+|^git@.+"
			// +usage=Branch, tag or commit to read
			// +ui:label=Revision
			revision: *"HEAD" | string
			// +usage=Directories to match, as glob paths. The template reads path.path and path.basename
			// +ui:label=Directories
			// +ui:itemLabel=path
			directories?: [...{
				// +usage=Glob path of the directories, such as apps/*
				// +ui:label=Path
				// +ui:placeholder=apps/*
				path: string
				// +usage=Leave out the directories this path matches, rather than add them
				// +ui:label=Exclude
				exclude: *false | bool
			}]
			// +usage=JSON or YAML files to match, as glob paths. Each file's fields become parameters
			// +ui:label=Files
			// +ui:itemLabel=path
			files?: [...{
				// +usage=Glob path of the files, such as clusters/*/config.json
				// +ui:label=Path
				// +ui:placeholder=clusters/*/config.json
				path: string
				// +usage=Leave out the files this path matches, rather than add them
				// +ui:label=Exclude
				exclude: *false | bool
			}]
		}
		// +usage=Clusters Argo CD knows: one Application per cluster. The template reads name and server
		// +ui:label=Clusters
		clusters?: {
			// +usage=Labels a cluster's Argo CD Secret must carry. Without it, every cluster, the one Argo CD runs in included
			// +ui:label=Match Labels
			matchLabels?: [string]: string
		}
	}

	_leaf: {
		in: #Leaf
		out: {
			if in.list != _|_ {list: elements: in.list.elements}
			if in.git != _|_ {
				git: {
					repoURL:  in.git.repoURL
					revision: in.git.revision
					if in.git.directories != _|_ {directories: in.git.directories}
					if in.git.files != _|_ {files: in.git.files}
				}
			}
			if in.clusters != _|_ {
				clusters: {
					if in.clusters.matchLabels != _|_ {selector: matchLabels: in.clusters.matchLabels}
				}
			}
		}
		kinds: [for k in ["list", "git", "clusters"] if in[k] != _|_ {k}]
	}

	_generators: [for g in parameter.generators {
		_kinds: [for k in ["list", "git", "clusters", "matrix"] if g[k] != _|_ {k}]
		if g.matrix != _|_ {
			out: matrix: generators: [for m in g.matrix.generators {(_leaf & {in: m}).out}]
			inner: [for m in g.matrix.generators {(_leaf & {in: m}).kinds}]
		}
		if g.matrix == _|_ {
			out: (_leaf & {in: {
				if g.list != _|_ {list: g.list}
				if g.git != _|_ {git: g.git}
				if g.clusters != _|_ {clusters: g.clusters}
			}}).out
		}
		kinds: _kinds
		git: *g.git | {}
	}]

	_app: parameter.template

	output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "ApplicationSet"
		metadata: {
			name:      context.name
			namespace: parameter.argoNamespace
		}
		spec: {
			goTemplate: parameter.goTemplate
			if parameter.goTemplate {goTemplateOptions: ["missingkey=error"]}
			generators: [for g in _generators {g.out}]
			template: {
				metadata: {
					name: _app.name
					// Deleting an Application deletes what Argo CD applied for it.
					if _app.cascade {finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				}
				spec: {
					project: _app.project
					source: {
						// Argo CD reads an oci:// repoURL as the chart itself.
						if _app.chart != _|_ if _app.repoURL =~ "^oci://" {
							repoURL: "\(_app.repoURL)/\(_app.chart)"
							path:    "."
						}
						if _app.chart != _|_ if _app.repoURL !~ "^oci://" {
							repoURL: _app.repoURL
							chart:   _app.chart
						}
						if _app.path != _|_ {
							repoURL: _app.repoURL
							path:    _app.path
						}
						targetRevision: _app.targetRevision
						if _app.helm != _|_ {
							helm: {
								if _app.helm.releaseName != _|_ {releaseName: _app.helm.releaseName}
								if _app.helm.values != _|_ {values: yaml.Marshal(_app.helm.values)}
								if _app.helm.valueFiles != _|_ {valueFiles: _app.helm.valueFiles}
							}
						}
					}
					destination: {
						namespace: *_app.destination.namespace | context.namespace
						if _app.destination.name != _|_ {name: _app.destination.name}
						if _app.destination.name == _|_ {server: _app.destination.server}
					}
					syncPolicy: {
						if _app.autoSync {automated: {prune: _app.prune, selfHeal: _app.selfHeal}}
						syncOptions: [
							if _app.createNamespace {"CreateNamespace=true"},
							if _app.serverSideApply {"ServerSideApply=true"},
						]
					}
				}
			}
			if parameter.preserveResourcesOnDeletion || parameter.applicationsSync != _|_ {
				syncPolicy: {
					if parameter.preserveResourcesOnDeletion {preserveResourcesOnDeletion: true}
					if parameter.applicationsSync != _|_ {applicationsSync: parameter.applicationsSync}
				}
			}
		}
	}

	errs: [
		for i, g in _generators if len(g.kinds) != 1 {"generator \(i + 1): give one of list, git, clusters or matrix"},
		for i, g in _generators if g.inner != _|_ if len(g.inner) != 2 {"generator \(i + 1): a matrix takes exactly two generators"},
		for i, g in _generators if g.inner != _|_ for j, k in g.inner if len(k) != 1 {"generator \(i + 1), matrix generator \(j + 1): give one of list, git or clusters"},
		for i, g in _generators if g.git.repoURL != _|_ if g.git.directories == _|_ && g.git.files == _|_ {"generator \(i + 1): git takes directories or files"},
		for i, g in _generators if g.git.repoURL != _|_ if g.git.directories != _|_ && g.git.files != _|_ {"generator \(i + 1): git takes directories or files, not both"},
		for i, g in parameter.generators if g.matrix != _|_ for j, m in g.matrix.generators if m.git != _|_ if m.git.directories == _|_ && m.git.files == _|_ {"generator \(i + 1), matrix generator \(j + 1): git takes directories or files"},
		for i, g in parameter.generators if g.matrix != _|_ for j, m in g.matrix.generators if m.git != _|_ if m.git.directories != _|_ && m.git.files != _|_ {"generator \(i + 1), matrix generator \(j + 1): git takes directories or files, not both"},
		for i, g in parameter.generators if g.list != _|_ for j, e in g.list.elements if len(e) == 0 {"generator \(i + 1): list element \(j + 1) is empty"},
		for i, g in parameter.generators if g.matrix != _|_ for j, m in g.matrix.generators if m.list != _|_ for k, e in m.list.elements if len(e) == 0 {"generator \(i + 1), matrix generator \(j + 1): list element \(k + 1) is empty"},
		if _app.chart != _|_ && _app.path != _|_ {"template: give a chart or a path, not both"},
		if _app.chart == _|_ && _app.path == _|_ {"template: give a chart, from a Helm repository or OCI registry, or a path in a Git repository"},
		if _app.destination.name != _|_ && _app.destination.server != "https://kubernetes.default.svc" {"template: give the destination cluster's name or its server, not both"},
	]

	parameter: {
		// +usage=Where the parameters come from: each generator yields a set per Application, and the template reads them
		// +ui:label=Generators
		generators: [...{
			#Leaf
			// +usage=Every combination of two generators' parameters: one Application per pair
			// +ui:label=Matrix
			matrix?: {
				// +usage=The two generators to combine: list, git or clusters
				// +ui:label=Generators
				generators: [...#Leaf]
			}
		}] & [_, ...]
		// +usage=Read the template as a Go template, where a parameter is written {{.name}}. Off, Argo CD's older form, without the dot. On, a parameter the template names but a generator doesn't yield is an error
		// +ui:label=Go Template
		goTemplate: *true | bool
		// +usage=The Application written for each set of parameters. Any text may carry parameters, such as {{.path.basename}}
		// +ui:label=Template
		template: {
			// +usage=Application name, unique per set of parameters, such as {{.path.basename}}
			// +ui:label=Name
			// +ui:placeholder={{.path.basename}}
			name: string
			// +usage=Git repository, Helm repository (https://) or OCI registry (oci://) to sync from
			// +ui:label=Repository URL
			// +ui:placeholder=https://github.com/argoproj/argocd-example-apps
			repoURL: string
			// +usage=Chart name, from a Helm repository or OCI registry
			// +ui:label=Chart
			chart?: string
			// +usage=Directory of manifests, a Kustomization or a chart in the Git repository, such as {{.path.path}}
			// +ui:label=Path
			// +ui:placeholder={{.path.path}}
			path?: string
			// +usage=Chart version, or the Git branch, tag or commit to sync
			// +ui:label=Target Revision
			targetRevision: *"HEAD" | string
			// +usage=Helm options, for a chart from any source
			// +ui:label=Helm
			helm?: {
				// +usage=Helm release name. Default: the Application's name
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
			// +usage=Where Argo CD applies what each Application syncs
			// +ui:label=Destination
			destination: {
				// +usage=Namespace to apply into, such as {{.path.basename}}. Default: the component's
				// +ui:label=Namespace
				namespace?: string
				// +usage=Cluster as Argo CD names it, instead of server, such as {{.name}} from a clusters generator
				// +ui:label=Cluster Name
				name?: string
				// +usage=Cluster API server, such as {{.server}} from a clusters generator. Default: the cluster Argo CD runs in
				// +ui:label=Server
				server: *"https://kubernetes.default.svc" | string
			}
			// +usage=Argo CD project the Applications belong to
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
			// +usage=Delete what Argo CD applied for an Application when it is removed. Without it, what was applied stays
			// +ui:advanced
			// +ui:label=Cascade
			cascade: *true | bool
		}
		// +usage=Keep the Applications, and what they applied, when the ApplicationSet is deleted
		// +ui:advanced
		// +ui:label=Preserve on Deletion
		preserveResourcesOnDeletion: *false | bool
		// +usage=What Argo CD may do to the Applications it generated: create-only, create-update, create-delete, or sync for all three. Without it, the ApplicationSet controller's own policy applies
		// +ui:advanced
		// +ui:label=Applications Sync
		applicationsSync?: "create-only" | "create-update" | "create-delete" | "sync"
		// +usage=Namespace Argo CD watches for ApplicationSets, where this one is written
		// +ui:advanced
		// +ui:label=Argo CD Namespace
		argoNamespace: *"argocd" | string
	}
}
