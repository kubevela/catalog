rgd: {
	type:        "component"
	description: "A kro ResourceGraphDefinition: a new API, from a schema, whose every instance kro creates and manages a group of resources for, in dependency order."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kro.run/v1alpha1"
				kind:       "ResourceGraphDefinition"
			}
			type: "resourcegraphdefinitions.kro.run"
		}
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_state: *context.output.status.state | ""
				isHealth: _state == "Active" && len([for c in _conditions if c.type == "Ready" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_state: *context.output.status.state | ""
				_down: [for t in ["GraphAccepted", "GraphRevisionsResolved", "KindReady", "ControllerReady", "Ready"] for c in _conditions if c.type == t && c.status != "True" {c}]
				_ready: len([for c in _conditions if c.type == "Ready" && c.status == "True" {c}]) > 0
				message: [
					if _state == "Active" && _ready {"Active"},
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if _state != "" {_state},
					"Waiting for kro",
				][0]
				"""#
			details: #"""
				$schema: context.output.spec.schema
				api: "\(*$schema.group | "kro.run")/\($schema.apiVersion), \($schema.kind)"
				resources: "\(len(*context.output.spec.resources | []))"
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "kro.run/v1alpha1"
		kind:       "ResourceGraphDefinition"
		metadata: name: context.name
		spec: {
			schema: {
				apiVersion: parameter.schema.apiVersion
				kind:       parameter.schema.kind
				group:      parameter.schema.group
				scope:      parameter.schema.scope
				for k in ["plural", "shortNames", "categories", "spec", "status", "types"] if parameter.schema[k] != _|_ {
					(k): parameter.schema[k]
				}
			}
			resources: [for r in parameter.resources {
				id: r.id
				for k in ["template", "externalRef", "readyWhen", "includeWhen", "forEach"] if r[k] != _|_ {
					(k): r[k]
				}
			}]
		}
	}

	if parameter.aggregationRole && parameter.schema.plural != _|_ {
		outputs: "aggregation-role": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: {
				name: "kro:controller:\(parameter.schema.plural).\(parameter.schema.group)"
				labels: "rbac.kro.run/aggregate-to-controller": "true"
			}
			rules: [{
				apiGroups: [parameter.schema.group]
				resources: [parameter.schema.plural, "\(parameter.schema.plural)/status"]
				verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
			}]
		}
	}

	errs: [
		if parameter.aggregationRole && parameter.schema.plural == _|_ {
			"aggregationRole needs schema.plural: kro names the kind's resource with an English pluraliser this definition can't repeat, so set schema.plural to that name, such as webapps"
		},
		for r in parameter.resources if (r.template != _|_) == (r.externalRef != _|_) {
			"resource \(r.id) needs exactly one of template or externalRef"
		},
		for r in parameter.resources if r.externalRef != _|_ if (r.externalRef.metadata.name != _|_) == (r.externalRef.metadata.selector != _|_) {
			"resource \(r.id)'s externalRef needs exactly one of metadata.name or metadata.selector"
		},
		for i, r in parameter.resources for j, o in parameter.resources if j < i if o.id == r.id {
			"resource id \(r.id) is used twice"
		},
	]

	parameter: {
		// +usage=The API the RGD makes: its kind, group and version, whether instances are namespaced, and the schema of their spec and status. kro writes a CRD for it. Kind, group, version and scope can't change once the RGD exists
		// +ui:label=Schema
		schema: {
			// +usage=Kind of the new API, in PascalCase, such as WebApp
			// +ui:label=Kind
			// +ui:placeholder=WebApp
			kind: =~"^[A-Z][a-zA-Z0-9]{0,62}$"
			// +usage=API group of the new kind. Default: kro.run
			// +ui:label=Group
			// +ui:placeholder=platform.example.com
			group: *"kro.run" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=Version of the new kind, such as v1alpha1 or v1. Default: v1alpha1
			// +ui:label=Kind Version
			apiVersion: *"v1alpha1" | =~"^v[0-9]+(alpha[0-9]+|beta[0-9]+)?$"
			// +usage=Namespaced for instances in a namespace, or Cluster for cluster-wide ones
			// +ui:label=Scope
			scope: *"Namespaced" | "Cluster"
			// +usage=Plural of the kind, which names its resource and CRD. Default: kro's English plural of the lowercased kind, which is not always right, such as podinfoes for PodInfo. Can't change once the RGD exists. Needed by aggregationRole
			// +ui:advanced
			// +ui:label=Plural
			plural?: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
			// +usage=Short names kubectl takes for the kind, such as wa
			// +ui:advanced
			// +ui:label=Short Names
			shortNames?: [...string]
			// +usage=Categories the kind joins, so kubectl get on a category lists its instances
			// +ui:advanced
			// +ui:label=Categories
			categories?: [...string]
			// +usage=Fields of an instance's spec in kro's SimpleSchema, each a type with optional markers, such as replicas: integer | default=1 minimum=1, or a nested object of fields
			// +ui:type=YAML
			// +ui:label=Spec
			spec?: {...}
			// +usage=Fields of an instance's status, each a CEL expression over the resources, such as availableReplicas: ${deployment.status.availableReplicas}, and conditions for the author's own status conditions
			// +ui:type=YAML
			// +ui:label=Status
			status?: {...}
			// +usage=Types of your own in SimpleSchema, by name, which spec fields can name as their type
			// +ui:type=YAML
			// +ui:advanced
			// +ui:label=Types
			types?: {...}
		}
		// +usage=The resources kro creates for each instance, or reads from the cluster, in the order their CEL references give. Each is a template or an externalRef
		// +ui:label=Resources
		// +ui:rowKey=id
		// +ui:itemLabel=id
		resources: [...{
			// +usage=Name the other resources' CEL expressions use for this one, such as deployment. A CEL identifier: letters, digits and underscores, not starting with a digit
			// +ui:label=ID
			id: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=The Kubernetes object to create, with CEL expressions in ${...} over schema.spec and the other resources
			// +ui:type=YAML
			// +ui:label=Template
			template?: {...}
			// +usage=An existing object to read instead of creating one, which other resources can then refer to
			// +ui:label=External Reference
			externalRef?: {
				// +usage=API version of the object, such as v1
				// +ui:label=API Version
				apiVersion: string
				// +usage=Kind of the object, such as ConfigMap
				// +ui:label=Kind
				kind: string
				// +usage=Which object, by name or by label selector
				// +ui:label=Metadata
				metadata: {
					// +usage=Name of the object. Give this or selector
					// +ui:label=Name
					name?: string & !=""
					// +usage=Namespace of the object. Default: the instance's own for a name; every namespace for a selector
					// +ui:label=Namespace
					namespace?: string
					// +usage=Label selector reading every matching object as a collection, as a Kubernetes label selector or a CEL expression. Give this or name
					// +ui:type=YAML
					// +ui:label=Selector
					selector?: _
				}
			}
			// +usage=CEL expressions, each in ${...}, that must all be true for the resource to count as ready, such as ${deployment.status.availableReplicas > 0}. Default: ready once it exists
			// +ui:label=Ready When
			readyWhen?: [...string]
			// +usage=CEL expressions, each in ${...}, that must all be true for kro to create the resource. Default: always created
			// +ui:label=Include When
			includeWhen?: [...string]
			// +usage=Expands the resource into a collection: each entry names a variable and a CEL expression giving a list, such as region: ${schema.spec.regions}, and kro creates one resource per element, or per combination with several
			// +ui:advanced
			// +ui:label=For Each
			forEach?: [...{[string]: string}]
		}]
		// +usage=Also create a ClusterRole labelled rbac.kro.run/aggregate-to-controller: "true" that grants the kind this RGD makes and its status, for kro installed with controllerAccess aggregation. Needs schema.plural. Roles for the kinds the resources use are still yours to write. Default: false
		// +ui:advanced
		// +ui:label=Aggregation Role
		aggregationRole: *false | bool
	}
}
