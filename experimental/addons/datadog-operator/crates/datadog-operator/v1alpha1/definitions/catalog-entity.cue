import (
	"encoding/json"
	"list"
)

"catalog-entity": {
	type:        "component"
	description: "An entity in Datadog's Software Catalog other than a service, through a DatadogGenericResource: a system, a datastore, a queue or an API. Register a service with the catalog trait on its component."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogGenericResource"
			}
			type: "datadoggenericresources.datadoghq.com"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: (*_s.syncStatus | "") == "OK" && (*_s.id | "") != "" && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				_sync: *_s.syncStatus | ""
				_id: *_s.id | ""
				message: [
					for c in _errors if _sync != "" && _sync != "OK" {"\(_sync): \(c.message)"},
					for c in _errors {"Error: \(c.message)"},
					if _sync != "" && _sync != "OK" {_sync},
					if _sync == "OK" && _id != "" {"Synced to Datadog as \(_id)"},
					"Waiting for the Datadog Operator: its generic resource controller is on with the addon's apiResources.genericResources",
				][0]
				"""#
			details: #"""
				if context.output.status.id != _|_ {id: context.output.status.id}
				if context.output.status.state != _|_ {state: context.output.status.state}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.links != _|_ for i, l in parameter.links if l.url == _|_ {"link \(i) has no url"},
		for k in ["components", "type", "componentOf", "implementedBy"] if parameter[k] != _|_ if !list.Contains(_specFields[parameter.kind], k) {
			"\(k) is not a field of a \(parameter.kind) entity"
		},
	]

	// The spec fields each kind takes, per Datadog's entity schema v3.
	_specFields: {
		system: ["components", "tier", "lifecycle"]
		datastore: ["type", "tier", "lifecycle", "componentOf"]
		queue: ["type", "tier", "lifecycle", "componentOf"]
		api: ["type", "implementedBy", "tier", "lifecycle"]
	}

	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: context.name
		spec: {
			type: "software_catalog_entity"
			jsonSpec: json.Marshal({
				apiVersion: "v3"
				kind:       parameter.kind
				metadata: {
					name: [if parameter.name != _|_ {parameter.name}, context.name][0]
					for k in ["displayName", "description", "owner", "tags", "links", "contacts"] if parameter[k] != _|_ {(k): parameter[k]}
				}
				_spec: {for k in _specFields[parameter.kind] if parameter[k] != _|_ {(k): parameter[k]}}
				if len(_spec) > 0 {spec: _spec}
			})
		}
	}

	parameter: {
		// +usage=What it is: system (a group of components), datastore, queue or api
		// +ui:label=Kind
		kind: "system" | "datastore" | "queue" | "api"
		// +usage=Entity name in the catalog. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=Name shown in Datadog
		// +ui:label=Display Name
		displayName?: string
		// +usage=What it is for
		// +ui:label=Description
		description?: string
		// +usage=Team that owns it, by its Datadog team handle
		// +ui:label=Owner
		owner?: string
		// +usage=Tags on the entity, as key:value
		// +ui:label=Tags
		tags?: [...string]
		// +usage=Links to its runbooks, docs, repositories and dashboards
		// +ui:label=Links
		// +ui:itemLabel=name
		links?: [...#Link]
		// +usage=How to reach the people who run it
		// +ui:label=Contacts
		// +ui:itemLabel=type
		contacts?: [...#Contact]
		if kind == "system" {
			// +usage=Entities in the system, as kind:name, such as service:shop
			// +ui:label=Components
			components?: [...string]
		}
		if kind != "system" {
			// +usage=Its type, such as postgres for a datastore, kafka for a queue, or openapi for an API
			// +ui:label=Type
			type?: string
		}
		if kind == "datastore" || kind == "queue" {
			// +usage=Systems it is part of, as system:name
			// +ui:label=Component Of
			componentOf?: [...string]
		}
		if kind == "api" {
			// +usage=Services that implement it, as service:name
			// +ui:label=Implemented By
			implementedBy?: [...string]
		}

		// +usage=How critical it is, as your organisation ranks it, such as 1 or high
		// +ui:label=Tier
		tier?: string
		// +usage=Where it is in its life, such as production, experimental or deprecated
		// +ui:label=Lifecycle
		lifecycle?: string
	}

	#Link: {
		// +usage=Link name
		// +ui:label=Name
		name: string
		// +usage=Kind of link, such as runbook, doc, repo or dashboard
		// +ui:label=Type
		type: *"other" | string
		// +usage=Its URL
		// +ui:label=URL
		url: =~"^https?://.+"
		// +usage=Where it is hosted, such as GitHub or Confluence
		// +ui:label=Provider
		provider?: string
	}
	#Contact: {
		// +usage=Kind of contact, such as email, slack or microsoft-teams
		// +ui:label=Type
		type: string
		// +usage=The address, channel URL or handle
		// +ui:label=Contact
		contact: string
		// +usage=Who it reaches
		// +ui:label=Name
		name?: string
	}
}
