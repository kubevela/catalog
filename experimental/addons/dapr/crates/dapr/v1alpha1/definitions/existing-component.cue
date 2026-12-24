import (
	"list"
	"strings"
	"vela/kube"
)

"existing-component": {
	type:        "source"
	alias:       "Dapr Existing Component"
	description: "A Dapr Component another Application made in this Application's namespace, such as a platform team's state store: its type, which of this crate's definitions it is, its version and the apps it is scoped to, for components to name it and for the Application to stop early when it is missing, of the wrong kind, or not for its app. Reads no metadata, so no credential passes through."
}

template: {
	schema: {
		name:    string
		type:    string
		kind:    string
		version: string
		scopes: [...string]
	}

	// A Component that goes away should stop the next deploy, not be served from cache.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "fail"
	}

	parameter: {
		// +usage=The Component's name, which is what apps pass to Dapr's APIs. Dapr loads Components from the app's own namespace only, so it is read from the Application's
		// +ui:label=Component
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The building block the app expects it to be: anything else is refused before the Application deploys
		// +ui:label=Expected Kind
		// +ui:optionLabel=state-store:State Store
		// +ui:optionLabel=pubsub:Pub/Sub
		// +ui:optionLabel=binding:Binding
		// +ui:optionLabel=secret-store:Secret Store
		// +ui:optionLabel=config-store:Configuration Store
		// +ui:optionLabel=component:Other
		kind?: "state-store" | "pubsub" | "binding" | "secret-store" | "config-store" | "component"
		// +usage=The app id of the app that will use it: a Component scoped to other apps is refused, since that app's sidecar wouldn't load it
		// +ui:label=App ID
		appId?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_get: kube.#Get & {
		$params: resource: {
			apiVersion: "dapr.io/v1alpha1"
			kind:       "Component"
			metadata: {name: parameter.name, namespace: context.namespace}
		}
	}
	_c:      _get.$returns
	_type:   *_c.spec.type | ""
	_block:  strings.Split(_type, ".")[0]
	_kinds:  {state: "state-store", pubsub: "pubsub", bindings: "binding", secretstores: "secret-store", configuration: "config-store"}
	_kind:   *_kinds[_block] | "component"
	_scopes: *_c.scopes | []

	errs: [
		if parameter.kind != _|_ if parameter.kind != _kind {
			"Component \(parameter.name) in \(context.namespace) is a \(_kind) (\(_type)), not a \(parameter.kind)"
		},
		if parameter.appId != _|_ if len(_scopes) > 0 if !list.Contains(_scopes, parameter.appId) {
			"Component \(parameter.name) in \(context.namespace) is scoped to \(strings.Join(_scopes, ", ")): \(parameter.appId)'s sidecar won't load it"
		},
	]

	output: {
		name:    parameter.name
		type:    _type
		kind:    _kind
		version: [if (*_c.spec.version | "") != "" {_c.spec.version}, "v1"][0]
		scopes:  _scopes
	}
}
