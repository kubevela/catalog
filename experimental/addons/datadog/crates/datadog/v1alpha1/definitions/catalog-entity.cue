import (
	"encoding/base64"
	"encoding/json"
	"strings"
	"vela/http"
	"vela/kube"
)

"catalog-entity": {
	type:        "source"
	alias:       "Datadog Catalog Entity"
	description: "A service, or another entity, from Datadog's Software Catalog: its owner, tier, lifecycle, tags and languages, for components and traits to label with. Reads the key from the datadog-credentials Config in the Application's namespace and keeps it out of what it caches."
}

template: {
	schema: {
		ref:         string
		name:        string
		kind:        string
		namespace:   string
		displayName: string
		description: string
		owner:       string
		tier:        string
		lifecycle:   string
		tags: [...string]
		languages: [...string]
	}

	// The catalog changes by hand, rarely; a failed refresh keeps serving the last good entity.
	storage: {
		storageTTL:     "10m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=Name of the entity in the catalog, such as shop
		// +ui:label=Name
		name: =~"^[A-Za-z0-9][A-Za-z0-9_.-]*$"
		// +usage=Kind of the entity: service, datastore, queue, system or api. Default: service
		// +ui:label=Kind
		// +ui:optionLabel=api:API
		kind: *"service" | "datastore" | "queue" | "system" | "api"
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with apm_service_catalog_read
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: context.namespace
	_site: kube.#Get & {
		$params: resource: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "\(parameter.credentials)-site", namespace: _ns}}
	}
	_secret: kube.#Get & {
		$params: resource: {apiVersion: "v1", kind: "Secret", metadata: {name: parameter.credentials, namespace: _ns}}
	}
	_siteData: _site.$returns.data
	// The API host comes from the site, checked against Datadog's: the ConfigMap is readable and writable by more people than the Secret, so it never names where the keys are sent.
	_sites: ["datadoghq.com", "us3.datadoghq.com", "us5.datadoghq.com", "ap1.datadoghq.com", "ap2.datadoghq.com", "uk1.datadoghq.com", "datadoghq.eu", "ddog-gov.com", "us2.ddog-gov.com"]
	_cfg: {
		if _siteData.site != _|_ for s in _sites if s == _siteData.site {
			hasAppKey: *_siteData.hasAppKey | "false"
			apiURL:    "https://api.\(s)"
		}
	}
	_badSite: [if _siteData.site != _|_ for s in _sites if s == _siteData.site {false}, true][0]
	_data:    _secret.$returns.data
	_hasKeys: _data["api-key"] != _|_ && _data["app-key"] != _|_
	_ref:     "\(parameter.kind):\(parameter.name)"

	// Called only with both keys and a whole URL, so no error from the call can print a request holding a key.
	then: {
		if _cfg.hasAppKey == "true" if _data["api-key"] != _|_ if _data["app-key"] != _|_ if _cfg.apiURL != _|_ {
			get: http.#Get & {
				$params: {
					url: "\(_cfg.apiURL)/api/v2/catalog/entity?filter%5Bref%5D=\(_ref)&include=schema"
					request: header: {
						"Content-Type":       "application/json"
						"DD-API-KEY":         "\(base64.Decode(null, _data["api-key"]))"
						"DD-APPLICATION-KEY": "\(base64.Decode(null, _data["app-key"]))"
					}
				}
			}
		}
	}
	_r: then.get.$returns

	// Datadog never echoes a key, but a proxy in between might: the keys are taken out of anything raised.
	_redact: {
		in:  string
		out: strings.Replace(strings.Replace(in, "\(base64.Decode(null, _data["api-key"]))", "[redacted]", -1), "\(base64.Decode(null, _data["app-key"]))", "[redacted]", -1)
	}
	_body: [if _r.statusCode != _|_ if json.Valid(_r.body) {json.Unmarshal(_r.body)}, null][0]
	_errs: [if (_body & {errors: [...]}) != _|_ for e in _body.errors {
		[if (e & string) != _|_ {e}, if e.detail != _|_ {e.detail}, if e.title != _|_ {e.title}, "an error"][0]
	}]
	_entities: [if _r.statusCode == 200 for e in *_body.data | [] {e}]
	_schemas: [if _r.statusCode == 200 for i in *_body.included | [] if i.type == "schema" {i.attributes.schema}]

	errs: [
		if _site.$returns.data != _|_ if _badSite {"The \(parameter.credentials) Config names no Datadog site"},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {"The \(parameter.credentials) Config has no application key, which catalog-entity needs, with apm_service_catalog_read"},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey == "true" && !_hasKeys {"The \(parameter.credentials) Config's Secret has no api-key or app-key"},
		if _r.statusCode != _|_ if _r.statusCode != 200 {
			(_redact & {in: "Datadog answered \(_r.statusCode)\([if len(_errs) > 0 {": " + strings.Join(_errs, "; ")}, ""][0])"}).out
		},
		if _r.statusCode != _|_ if _r.statusCode == 200 && len(_entities) == 0 {"No \(parameter.kind) named \(parameter.name) in Datadog's Software Catalog"},
	]

	_e: [for e in _entities {e.attributes}, {}][0]
	_s: [for s in _schemas {s}, {}][0]
	output: {
		ref:         _ref
		name:        *_e.name | parameter.name
		kind:        *_e.kind | parameter.kind
		namespace:   *_e.namespace | "default"
		displayName: *_e.displayName | *_s.metadata.displayName | ""
		description: *_e.description | ""
		owner:       *_e.owner | *_s.metadata.owner | ""
		tier:        *_s.spec.tier | ""
		lifecycle:   *_s.spec.lifecycle | ""
		tags: *_e.tags | *_s.metadata.tags | []
		languages: *_s.spec.languages | []
	}
}
