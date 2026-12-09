import (
	"encoding/json"
	"vela/test"
)

// The key strings: they must reach Datadog's headers and nothing else.
_apiKeyValue: "0123456789abcdef0123456789abcdef"
_appKeyValue: "fedcba9876543210fedcba9876543210fedcba98"

_site: {
	_appKey: *"true" | string
	out: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "datadoghq.com", hasAppKey: _appKey}
	}
}
_secretWith: {
	_keys: {...}
	out: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: name: "datadog"
		type:       "Opaque"
		stringData: _keys
	}
}
_secret: (_secretWith & {_keys: {"api-key": _apiKeyValue, "app-key": _appKeyValue}}).out
_apiOnly: (_secretWith & {_keys: {"api-key": _apiKeyValue}}).out

_shop: json.Marshal({
	data: [{
		id:   "3b1e7c2a"
		type: "entity"
		attributes: {
			apiVersion:  "v3"
			kind:        "service"
			name:        "shop"
			namespace:   "default"
			displayName: "Shop"
			description: "The shop front end"
			owner:       "team-shop"
			tags: ["tier:web", "env:prod"]
		}
		relationships: schema: data: {id: "s1", type: "schema"}
	}]
	included: [{
		id:   "s1"
		type: "schema"
		attributes: schema: {
			apiVersion: "v3"
			kind:       "service"
			metadata: {name: "shop", owner: "team-shop"}
			spec: {tier: "1", lifecycle: "production", languages: ["go"]}
		}
	}]
})

_entity: {
	definition: "datadog/v1alpha1/catalog-entity"
	context: {name: "catalog", namespace: "shop"}
}

"reads the entity with the keys from the Config's Secret, and caches none of them": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [_site.out, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 200, body: _shop}}
	expect: {
		output: {
			ref:         "service:shop"
			name:        "shop"
			kind:        "service"
			namespace:   "default"
			displayName: "Shop"
			description: "The shop front end"
			owner:       "team-shop"
			tier:        "1"
			lifecycle:   "production"
			tags: ["tier:web", "env:prod"]
			languages: ["go"]
		} @exact()
		calls: "vela/http": "#Get": [{$params: {
			url: "https://api.datadoghq.com/api/v2/catalog/entity?filter%5Bref%5D=service:shop&include=schema"
			request: {
				header: {"Content-Type": "application/json", "DD-API-KEY": _apiKeyValue, "DD-APPLICATION-KEY": _appKeyValue} @exact()
			}
		}}]
		// The namespace is in the cache key, so one namespace's entry, read with its own key, never serves another.
		storage: {ttl: "10m", onStaleFailure: "use-stale", keyInputs: ["namespace"], key: !~_apiKeyValue & !~_appKeyValue}
	}
}

"another kind is asked for by its ref": test.#SourceExec & _entity & {
	parameter: {name: "orders-db", kind: "datastore"}
	resources: [_site.out, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 200, body: #"{"data":[{"id":"x","attributes":{"name":"orders-db","kind":"datastore","owner":"team-data"}}]}"#}}
	expect: {
		output: {ref: "datastore:orders-db", owner: "team-data", tier: "", lifecycle: "", tags: [], languages: []}
		calls: "vela/http": "#Get": [{$params: url: =~"filter%5Bref%5D=datastore:orders-db&"}]
	}
}

"an entity the catalog doesn't have fails, naming it": test.#SourceExec & _entity & {
	parameter: name: "shpo"
	resources: [_site.out, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 200, body: #"{"data":[]}"#}}
	expect: error: =~"No service named shpo in Datadog's Software Catalog"
}

"a refused key fails with Datadog's reason, and never the key, even if something echoes it": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [_site.out, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 403, body: json.Marshal({errors: ["Forbidden for key \(_apiKeyValue) and \(_appKeyValue)"]})}}
	expect: error: =~"Datadog answered 403: Forbidden for key \\[redacted\\] and \\[redacted\\]" & !~_apiKeyValue & !~_appKeyValue
}

"a Config without an application key fails before calling Datadog": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [(_site & {_appKey: "false"}).out, _apiOnly]
	expect: {
		error: =~"The datadog Config has no application key, which catalog-entity needs" & !~_apiKeyValue
		calls: "vela/http"?: _|_
	}
}

"a Secret missing a key fails without calling Datadog or printing the other key": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [_site.out, _apiOnly]
	expect: {
		error: =~"The datadog Config's Secret has no api-key or app-key" & !~_apiKeyValue
		calls: "vela/http"?: _|_
	}
}

"no Config fails without a key in the error": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [_secret]
	expect: error: =~"datadog-site" & !~_apiKeyValue & !~_appKeyValue
}

"a server error fails the source, so a cached entity is served stale": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [_site.out, _secret]
	mocks: "vela/http": "#Get": {$returns: {statusCode: 503, body: "unavailable"}}
	expect: error: =~"Datadog answered 503" & !~_apiKeyValue & !~_appKeyValue
}

"a site that isn't Datadog's fails without sending the key anywhere": test.#SourceExec & _entity & {
	parameter: name: "shop"
	resources: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "evil.example.com", hasAppKey: "true"}
	}, _secret]
	expect: {
		error: =~"The datadog Config names no Datadog site" & !~_apiKeyValue
		calls: "vela/http"?: _|_
	}
}
