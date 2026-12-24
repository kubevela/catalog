import (
	"list"
	"strings"
)

"secret-env": {
	type:        "trait"
	alias:       "Secret as Env or Files"
	description: "Secrets from a store in the workload's environment, or mounted as files: an ExternalSecret for the component, read by its containers. Its health is the ExternalSecret's; the pods wait in CreateContainerConfigError until the Secret is there."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: true
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.outputs."secret-env".status.conditions | [] if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [for c in *context.outputs."secret-env".status.conditions | [] if c.type == "Ready" {c}]
				_secret: context.outputs."secret-env".spec.target.name
				message: [
					for c in _ready if c.status == "True" {"Synced to Secret \(_secret)"},
					for c in _ready if c.message != _|_ if c.message != "" {"\(*c.reason | "NotReady"): \(c.message). The workload's pods wait for Secret \(_secret)"},
					"Waiting for External Secrets to sync Secret \(_secret), which the workload's pods wait for",
				][0]
				"""#
			details: #"""
				secret: context.outputs."secret-env".spec.target.name
				"""#
		}
	}
}

template: {
	_name: *parameter.secretName | "\(context.name)-secret-env"
	_cronjob: context.output.kind == "CronJob"
	_pod: [if _cronjob {context.output.spec.jobTemplate.spec.template.spec}, context.output.spec.template.spec][0]
	_have: [for c in _pod.containers {c.name}]
	_targets: *parameter.containers | _have
	_remote: {
		in: {...}
		out: {
			key: in.remoteKey
			if in.property != _|_ {property: in.property}
			if in.version != _|_ {version: in.version}
		}
	}

	errs: [
		if parameter.data == _|_ if parameter.dataFrom == _|_ {"secret-env needs data or dataFrom: the keys to read"},
		if parameter.mount == "volume" if parameter.path == _|_ {"mount volume needs a path to mount the Secret at"},
		if parameter.mount != "volume" if parameter.path != _|_ {"path is for mount volume: env reads every key into the environment"},
		for t in _targets if len([for h in _have if h == t {h}]) == 0 {
			"no container \(t) in the workload: it has \(strings.Join(_have, ", "))"
		},
	]

	outputs: "secret-env": {
		apiVersion: "external-secrets.io/v1"
		kind:       "ExternalSecret"
		metadata: name: _name
		spec: {
			secretStoreRef: {name: parameter.store.name, kind: parameter.store.kind}
			target: {name: _name, creationPolicy: "Owner", deletionPolicy: "Retain"}
			refreshPolicy: parameter.refresh
			if parameter.refresh == "Periodic" {refreshInterval: *parameter.refreshInterval | "1h"}
			if parameter.data != _|_ {
				data: [for d in parameter.data {secretKey: d.key, remoteRef: (_remote & {in: d}).out}]
			}
			if parameter.dataFrom != _|_ {
				dataFrom: [for d in parameter.dataFrom {extract: (_remote & {in: d}).out}]
			}
		}
	}

	// Each container given the Secret, whole: a patch list merges by position, so the workload's own envFrom comes first.
	_containers: [for c in _pod.containers if list.Contains(_targets, c.name) {
		name: c.name
		if parameter.mount == "env" {
			envFrom: [if c.envFrom != _|_ for e in c.envFrom if (*e.secretRef.name | "") != _name {e}, {secretRef: name: _name}]
		}
		if parameter.mount == "volume" {
			volumeMounts: [if c.volumeMounts != _|_ for m in c.volumeMounts if m.name != "secret-env" {m}, {name: "secret-env", mountPath: parameter.path, readOnly: true}]
		}
	}]
	_patched: {
		// +patchKey=name
		containers: _containers
		if parameter.mount == "volume" {
			// +patchKey=name
			volumes: [{name: "secret-env", secret: secretName: _name}]
		}
	}

	patch: {
		if _cronjob {spec: jobTemplate: spec: template: spec: _patched}
		if !_cronjob {spec: template: spec: _patched}
	}

	parameter: {
		// +usage=The store to read from: a store component's name and kind
		// +ui:label=Store
		store: {
			// +usage=The store's name: the store component's
			// +ui:label=Name
			// +ui:type=ComponentSelect
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=SecretStore for a store in this namespace, ClusterSecretStore for a cluster one
			// +ui:label=Kind
			kind: *"SecretStore" | "ClusterSecretStore"
		}
		// +usage=Keys to read, each an environment variable or a file of that name
		// +ui:label=Data
		// +ui:rowKey=key
		// +ui:itemLabel=key
		data?: [...{
			// +usage=The variable or file name
			// +ui:label=Key
			key: =~"^[-._a-zA-Z0-9]+$"
			// +usage=The secret's name or path in the store
			// +ui:label=Remote Key
			remoteKey: string & !=""
			// +usage=One field of a JSON secret. Leave it out for the whole value
			// +ui:label=Property
			property?: string
			// +usage=The secret's version. Default: the newest
			// +ui:label=Version
			version?: string
		}]
		// +usage=JSON secrets whose fields are each read as a key
		// +ui:label=Data From
		// +ui:itemLabel=remoteKey
		dataFrom?: [...{
			// +usage=The secret's name or path in the store
			// +ui:label=Remote Key
			remoteKey: string & !=""
			// +usage=One field of it holding JSON, to read that instead
			// +ui:label=Property
			property?: string
			// +usage=The secret's version. Default: the newest
			// +ui:label=Version
			version?: string
		}]
		// +usage=env: every key an environment variable (envFrom). volume: every key a file under path
		// +ui:label=Mount
		// +ui:optionLabel=env:Environment variables
		// +ui:optionLabel=volume:Files in a volume
		mount: *"env" | "volume"
		// +usage=Where the files go in each container, such as /etc/shop/secrets
		// +ui:label=Path
		// +ui:placeholder=/etc/secrets
		// +ui:showWhen=mount == "volume"
		path?: =~"^/"
		// +usage=The containers to give it to. Default: every one
		// +ui:label=Containers
		containers?: [...string]
		// +usage=When ESO reads the store again: Periodic (every refreshInterval), OnChange or CreatedOnce. A changed environment variable reaches a pod only when it restarts
		// +ui:advanced
		// +ui:label=Refresh
		refresh: *"Periodic" | "OnChange" | "CreatedOnce"
		if refresh == "Periodic" {
			// +usage=How often a Periodic refresh reads the store, such as 15m. Default: 1h
			// +ui:advanced
			// +ui:label=Refresh Interval
			// +ui:type=Duration
			refreshInterval?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		}
		// +usage=The Secret's name. Default: the component's name, then -secret-env
		// +ui:advanced
		// +ui:label=Secret Name
		secretName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
}
