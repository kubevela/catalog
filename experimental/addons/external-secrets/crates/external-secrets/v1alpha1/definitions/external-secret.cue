"external-secret": {
	type:        "component"
	alias:       "External Secret"
	description: "A Kubernetes Secret External Secrets keeps in step with a store: an ExternalSecret reading keys from a store component's SecretStore or ClusterSecretStore, or with namespaces a ClusterExternalSecret writing the Secret into each of them. Workloads name the Secret; its values never pass through the Application."
	attributes: {
		// An ExternalSecret, or with namespaces a ClusterExternalSecret.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$failed: *context.output.status.failedNamespaces | []
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0 && len($failed) == 0
				"""#
			customStatus: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$failed: *context.output.status.failedNamespaces | []
				$provisioned: *context.output.status.provisionedNamespaces | []
				_cluster: context.output.kind == "ClusterExternalSecret"
				_secret: [if context.output.status.binding.name != _|_ {context.output.status.binding.name}, *context.output.spec.target.name | ""][0]
				message: [
					for f in $failed {"Failed in \(f.namespace): \(*f.reason | "not ready")"},
					if _cluster for c in _ready if c.status == "True" {"Synced to \(len($provisioned)) namespaces"},
					if !_cluster for c in _ready if c.status == "True" {"Synced to Secret \(_secret)"},
					for c in _ready if c.message != _|_ if c.message != "" {"\(*c.reason | "NotReady"): \(c.message)"},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for External Secrets to sync",
				][0]
				"""#
			details: #"""
				import "strings"
				_ces: context.output.kind == "ClusterExternalSecret"
				if !_ces && context.output.status.binding.name != _|_ {secret: context.output.status.binding.name}
				if !_ces && context.output.status.refreshTime != _|_ {refreshed: context.output.status.refreshTime}
				if _ces && context.output.status.provisionedNamespaces != _|_ {provisioned: strings.Join(context.output.status.provisionedNamespaces, ", ")}
				if _ces && context.output.status.failedNamespaces != _|_ {failed: strings.Join([for f in context.output.status.failedNamespaces {f.namespace}], ", ")}
				"""#
		}
	}
}

template: {
	_name: *parameter.secretName | context.name
	_remote: {
		in: {...}
		out: {
			key: in.remoteKey
			if in.property != _|_ {property: in.property}
			if in.version != _|_ {version: in.version}
			if in.decoding != _|_ {decodingStrategy: in.decoding}
		}
	}

	errs: [
		if parameter.data == _|_ if parameter.dataFrom == _|_ {"external-secret needs data or dataFrom: the keys to sync"},
		for i, d in *parameter.dataFrom | [] if d.extract == _|_ if d.find == _|_ || (d.find.name == _|_ && d.find.tags == _|_ && d.find.path == _|_) {
			"dataFrom \(i) needs extract, or find with name, tags or path"
		},
		if parameter.namespaces != _|_ if parameter.store.kind != "ClusterSecretStore" {
			"namespaces needs a ClusterSecretStore: a SecretStore serves its own namespace only"
		},
		if parameter.refreshInterval != _|_ if parameter.refresh != "Periodic" {
			"refreshInterval is for Periodic refresh: \(parameter.refresh) never refreshes on a timer"
		},
	]

	_spec: {
		secretStoreRef: {name: parameter.store.name, kind: parameter.store.kind}
		target: {
			name:           _name
			creationPolicy: parameter.creationPolicy
			deletionPolicy: parameter.deletionPolicy
			if parameter.immutable {immutable: true}
			let Meta = parameter.labels != _|_ || parameter.annotations != _|_
			if parameter.secretType != _|_ || Meta || parameter.template != _|_ {
				template: {
					if parameter.secretType != _|_ {type: parameter.secretType}
					if Meta {
						metadata: {
							if parameter.labels != _|_ {labels: parameter.labels}
							if parameter.annotations != _|_ {annotations: parameter.annotations}
						}
					}
					if parameter.template != _|_ {data: parameter.template}
				}
			}
		}
		refreshPolicy: parameter.refresh
		if parameter.refresh == "Periodic" {refreshInterval: *parameter.refreshInterval | "1h"}
		if parameter.syncWindows != _|_ {syncWindows: parameter.syncWindows}
		if parameter.data != _|_ {
			data: [for d in parameter.data {
				secretKey: d.key
				remoteRef: (_remote & {in: d}).out
			}]
		}
		if parameter.dataFrom != _|_ {
			dataFrom: [for d in parameter.dataFrom {
				if d.extract != _|_ {extract: (_remote & {in: d.extract}).out}
				if d.find != _|_ {
					find: {
						if d.find.name != _|_ {name: regexp: d.find.name}
						if d.find.tags != _|_ {tags: d.find.tags}
						if d.find.path != _|_ {path: d.find.path}
						if d.find.decoding != _|_ {decodingStrategy: d.find.decoding}
					}
				}
				if d.rewrite != _|_ {rewrite: d.rewrite}
			}]
		}
	}

	output: {
		apiVersion: "external-secrets.io/v1"
		if parameter.namespaces == _|_ {
			kind: "ExternalSecret"
			metadata: name: context.name
			spec: _spec
		}
		if parameter.namespaces != _|_ {
			kind: "ClusterExternalSecret"
			metadata: name: context.name
			spec: {
				externalSecretName: context.name
				if parameter.namespaces.names != _|_ {namespaces: parameter.namespaces.names}
				if parameter.namespaces.selector != _|_ {namespaceSelectors: [{matchLabels: parameter.namespaces.selector}]}
				externalSecretSpec: _spec
			}
		}
	}

	parameter: {
		// +usage=The store to read from: a store component's name and kind
		// +ui:label=Store
		store: {
			// +usage=The store's name: the store component's
			// +ui:label=Name
			// +ui:type=ComponentSelect
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=SecretStore for a store in this namespace, ClusterSecretStore for one any allowed namespace reads
			// +ui:label=Kind
			kind: *"SecretStore" | "ClusterSecretStore"
		}
		// +usage=The Secret to write. Default: the component's name
		// +ui:label=Secret Name
		secretName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Keys to write, each read from the store
		// +ui:label=Data
		// +ui:rowKey=key
		// +ui:itemLabel=key
		data?: [...{
			// +usage=The key in the Secret
			// +ui:label=Key
			key: =~"^[-._a-zA-Z0-9]+$"
			// +usage=The secret's name or path in the store, such as shop/db
			// +ui:label=Remote Key
			remoteKey: string & !=""
			// +usage=One field of a JSON secret, such as password. Leave it out for the whole value
			// +ui:label=Property
			property?: string
			// +usage=The secret's version, where the store keeps versions. Default: the newest
			// +ui:label=Version
			version?: string
			// +usage=How to decode the value: None, Base64, Base64URL, or Auto to try each. Default: None
			// +ui:label=Decoding
			decoding?: "None" | "Base64" | "Base64URL" | "Auto"
		}]
		// +usage=Many keys at once: a whole JSON secret's fields (extract), or every secret whose name or tags match (find)
		// +ui:label=Data From
		// +ui:oneOf
		dataFrom?: [...close({
			// +usage=Every field of one JSON secret, each a key in the Secret
			// +ui:label=Extract
			extract: {
				// +usage=The secret's name or path in the store
				// +ui:label=Remote Key
				remoteKey: string & !=""
				// +usage=One field of it holding JSON, to extract that instead
				// +ui:label=Property
				property?: string
				// +usage=The secret's version. Default: the newest
				// +ui:label=Version
				version?: string
				// +usage=How to decode the values: None, Base64, Base64URL or Auto
				// +ui:label=Decoding
				decoding?: "None" | "Base64" | "Base64URL" | "Auto"
			}
			#Rewrite
		}) | close({
			// +usage=Every secret matching all of these, each a key in the Secret named for it
			// +ui:label=Find
			find: {
				// +usage=A regular expression the secret's name must match
				// +ui:label=Name
				name?: string
				// +usage=Tags the secret must carry
				// +ui:label=Tags
				tags?: [string]: string
				// +usage=A path the secrets must sit under, for stores with paths
				// +ui:label=Path
				path?: string
				// +usage=How to decode the values: None, Base64, Base64URL or Auto
				// +ui:label=Decoding
				decoding?: "None" | "Base64" | "Base64URL" | "Auto"
			}
			#Rewrite
		})]
		// +usage=When ESO reads the store again: Periodic (every refreshInterval), OnChange (when this ExternalSecret changes) or CreatedOnce (once, then never)
		// +ui:label=Refresh
		refresh: *"Periodic" | "OnChange" | "CreatedOnce"
		if refresh == "Periodic" {
			// +usage=How often a Periodic refresh reads the store, as a duration such as 15m or 1h. Default: 1h
			// +ui:label=Refresh Interval
			// +ui:type=Duration
			refreshInterval?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		}
		// +usage=Times a Periodic refresh may run, or may not. A change to the ExternalSecret syncs at any time
		// +ui:advanced
		// +ui:label=Sync Windows
		syncWindows?: {
			// +usage=allow: refresh only inside the windows. deny: never inside them
			// +ui:label=Kind
			// +ui:optionLabel=allow:Allow
			// +ui:optionLabel=deny:Deny
			kind: *"allow" | "deny"
			// +usage=The windows, each a cron schedule and how long it lasts
			// +ui:label=Windows
			// +ui:itemLabel=schedule
			windows: [...{
				// +usage=When the window opens, as a cron schedule such as 0 9 * * 1-5
				// +ui:label=Schedule
				// +ui:type=Cron
				schedule: =~"^(@(annually|yearly|monthly|weekly|daily|midnight|hourly)|@every [^\\s]+.*|[^\\s]+( [^\\s]+){4})$"
				// +usage=How long it stays open, such as 8h
				// +ui:label=Duration
				// +ui:type=Duration
				duration: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
			}]
		}
		// +usage=The Secret's type, such as kubernetes.io/dockerconfigjson or kubernetes.io/tls. Default: Opaque
		// +ui:label=Secret Type
		// +ui:placeholder=Opaque
		secretType?: string
		// +usage=Labels on the Secret, for a tool that finds its Secrets by label
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Annotations on the Secret
		// +ui:advanced
		// +ui:label=Annotations
		annotations?: [string]: string
		// +usage=Keys built from what was fetched, each a Go template over the data keys. A template is kept in the Application as written, so put only references to fetched keys in it, never a secret
		// +ui:advanced
		// +ui:label=Template
		template?: [string]: string
		// +usage=Who owns the Secret. Owner: this ExternalSecret, which deletes it when it goes. Orphan: nobody, so it stays. Merge: an existing Secret, which gets the keys merged in
		// +ui:advanced
		// +ui:label=Creation Policy
		creationPolicy: *"Owner" | "Orphan" | "Merge"
		// +usage=What happens to the Secret when its keys go from the store. Retain: it keeps them. Delete: it is deleted. Merge: the keys go from it
		// +ui:advanced
		// +ui:label=Deletion Policy
		deletionPolicy: *"Retain" | "Delete" | "Merge"
		// +usage=Make the Secret immutable: ESO then never updates it
		// +ui:advanced
		// +ui:label=Immutable
		immutable: *false | bool
		// +usage=Write the Secret into each of these namespaces, through a ClusterExternalSecret, from a ClusterSecretStore
		// +ui:advanced
		// +ui:label=Namespaces
		namespaces?: {
			// +usage=Namespaces by name
			// +ui:label=Names
			names?: [...string]
			// +usage=Namespaces carrying these labels
			// +ui:label=Selector
			selector?: [string]: string
		}
	}

	// #Rewrite renames the keys an extract or a find gives.
	#Rewrite: {
		// +usage=Rewrites of the keys found, in order, such as a regexp dropping a prefix
		// +ui:label=Rewrite
		rewrite?: [...{
			// +usage=Replace what a regular expression matches
			// +ui:label=Regexp
			regexp?: {
				// +usage=The regular expression
				// +ui:label=Source
				source: string
				// +usage=What to put in its place
				// +ui:label=Target
				target: string
			}
		}]
	}
}
