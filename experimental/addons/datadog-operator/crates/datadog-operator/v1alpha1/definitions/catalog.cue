import "encoding/json"

catalog: {
	type:        "trait"
	description: "Registers the component as a service in Datadog's Software Catalog, through a DatadogGenericResource: who owns it, how critical it is, its links and contacts, and what it depends on."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_s: *context.outputs.catalog.status | {}
				_conditions: *_s.conditions | []
				_errors: [for c in _conditions if c.type == "Error" && c.status == "True" {c}]
				isHealth: (*_s.syncStatus | "") == "OK" && (*_s.id | "") != "" && len(_errors) == 0
				"""#
			customStatus: #"""
				_s: *context.outputs.catalog.status | {}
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
				if context.outputs.catalog.status.id != _|_ {id: context.outputs.catalog.status.id}
				if context.outputs.catalog.status.state != _|_ {state: context.outputs.catalog.status.state}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.links != _|_ for i, l in parameter.links if l.url == _|_ {"link \(i) has no url"},
	]

	outputs: catalog: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogGenericResource"
		metadata: name: "\(context.name)-catalog"
		spec: {
			type: "software_catalog_entity"
			jsonSpec: json.Marshal({
				apiVersion: "v3"
				kind:       "service"
				metadata: {
					name: [if parameter.name != _|_ {parameter.name}, context.name][0]
					for k in ["displayName", "description", "owner", "tags", "links", "contacts"] if parameter[k] != _|_ {(k): parameter[k]}
				}
				_spec: {for k in ["type", "tier", "lifecycle", "languages", "dependsOn", "componentOf"] if parameter[k] != _|_ {(k): parameter[k]}}
				if len(_spec) > 0 {spec: _spec}
			})
		}
	}

	parameter: {
		// +usage=Service name in the catalog, as its traces and logs name it. Default: the component's name
		// +ui:advanced
		// +ui:label=Name
		name?: string
		// +usage=Name shown in Datadog
		// +ui:label=Display Name
		displayName?: string
		// +usage=What the service does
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
		// +usage=Kind of service, such as web, grpc or function
		// +ui:label=Type
		type?: string
		// +usage=How critical it is, as your organisation ranks it, such as 1 or high
		// +ui:label=Tier
		tier?: string
		// +usage=Where it is in its life, such as production, experimental or deprecated
		// +ui:label=Lifecycle
		lifecycle?: string
		// +usage=Languages it is written in
		// +ui:label=Languages
		languages?: [...string]
		// +usage=Entities it depends on, as kind:name, such as service:payments or datastore:shop-db
		// +ui:label=Depends On
		dependsOn?: [...string]
		// +usage=Systems it is part of, as system:name
		// +ui:label=Component Of
		componentOf?: [...string]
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
