"kserve-v1alpha1-serving-runtime": {
	type:        "component"
	description: "A KServe serving runtime: the model server image that models of the formats it declares are served with, in the Application's namespace or for the whole cluster."
	annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-serving-runtime"
	labels: {
		"definition.oam.dev/crate":             "kserve"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "serving-runtime"
	}
	attributes: {
		crate:      "kserve"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		// KServe writes no status on a runtime, so there is no health to read: a message and details only.
		status: {
			customStatus: #"""
				import "strings"

				_formats: [for f in context.output.spec.supportedModelFormats {[if f.version != _|_ {"\(f.name) \(f.version)"}, f.name][0]}]
				_over: [if context.output.spec.protocolVersions != _|_ {" over \(strings.Join(context.output.spec.protocolVersions, ", "))"}, ""][0]
				message: [
					if context.output.spec.disabled {"Disabled"},
					"Serves \(strings.Join(_formats, ", "))\(_over)",
				][0]
				"""#
			details: #"""
				import "strings"

				kind: context.output.kind
				formats: strings.Join([for f in context.output.spec.supportedModelFormats {[if f.version != _|_ {"\(f.name) \(f.version)"}, f.name][0]}], ", ")
				if context.output.spec.protocolVersions != _|_ {protocols: strings.Join(context.output.spec.protocolVersions, ", ")}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "serving.kserve.io/v1alpha1"
		kind: [if parameter.scope == "cluster" {"ClusterServingRuntime"}, "ServingRuntime"][0]
		metadata: name: context.name
		spec: {
			supportedModelFormats: [for f in parameter.formats {
				name:       f.name
				autoSelect: f.autoSelect
				if f.version != _|_ {version: f.version}
				if f.priority != _|_ {priority: f.priority}
			}]
			if parameter.protocols != _|_ {protocolVersions: parameter.protocols}
			multiModel: parameter.multiModel
			disabled:   parameter.disabled
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			if parameter.tolerations != _|_ {tolerations: parameter.tolerations}

			// KServe merges a model's settings into the container by this name.
			containers: [{
				name:  "kserve-container"
				image: parameter.image
				if parameter.command != _|_ {command: parameter.command}
				if parameter.args != _|_ {args: parameter.args}
				if parameter.env != _|_ {
					env: [for e in parameter.env {
						name: e.name
						if e.value != _|_ {value: e.value}
						if e.secretRef != _|_ {valueFrom: secretKeyRef: {name: e.secretRef.name, key: e.secretRef.key}}
					}]
				}
				ports: [{containerPort: parameter.port, protocol: "TCP"}]
				if parameter.resources != _|_ {resources: parameter.resources}
			}]
		}
	}

	errs: [
		if parameter.env != _|_ for e in parameter.env if e.value != _|_ && e.secretRef != _|_ {
			"env \(e.name) takes a value or a secretRef, not both"
		},
		if parameter.env != _|_ for e in parameter.env if e.value == _|_ && e.secretRef == _|_ {
			"env \(e.name) needs a value or a secretRef"
		},
	]

	#Quantities: {
		// +usage=CPU, in cores (0.5) or millicores (500m)
		// +ui:label=CPU
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory, in bytes or with a suffix such as Mi or Gi
		// +ui:label=Memory
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
	}

	parameter: {
		// +usage=Who can use the runtime: namespace, models in the Application's namespace (a ServingRuntime); cluster, models in every namespace (a ClusterServingRuntime)
		// +ui:label=Scope
		scope: *"namespace" | "cluster"
		// +usage=Model server image
		// +ui:label=Image
		// +ui:placeholder=registry.example.com/kserve/sklearnserver:v0.21.0
		image: string
		// +usage=Model formats the server loads. A model of one of them with no runtime named is served by the runtime with autoSelect, highest priority first
		// +ui:label=Formats
		// +ui:rowKey=name
		// +ui:itemLabel=name
		formats: [...{
			// +usage=Format name, such as sklearn or huggingface
			// +ui:label=Name
			name: string
			// +usage=Format version, such as 1
			// +ui:label=Version
			version?: string
			// +usage=Serve models of this format that name no runtime
			// +ui:label=Auto Select
			autoSelect: *true | bool
			// +usage=Priority among the runtimes that auto-select the format; the highest wins
			// +ui:label=Priority
			priority?: int & >=1
		}] & [_, ...]
		// +usage=Inference protocols the server speaks: v1, v2 (Open Inference Protocol), grpc-v1, grpc-v2
		// +ui:label=Protocols
		protocols?: [...("v1" | "v2" | "grpc-v1" | "grpc-v2")]
		// +usage=Command for the server, if not the image's
		// +ui:advanced
		// +ui:label=Command
		command?: [...string]
		// +usage=Arguments for the server. KServe fills in {{.Name}} with the model's name
		// +ui:label=Args
		args?: [...string]
		// +usage=Environment variables for the server. A secret is given by reference, never by value
		// +ui:advanced
		// +ui:label=Env
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=Variable name
			// +ui:label=Name
			name: string
			// +usage=Value, for a variable that is not a secret
			// +ui:label=Value
			value?: string
			// +usage=Key of a Secret to read the value from, in the namespace of the model using the runtime
			// +ui:label=Secret Ref
			secretRef?: {
				// +usage=Name of the Secret
				// +ui:label=Name
				name: string
				// +usage=Key in the Secret that holds the value
				// +ui:label=Key
				key: string
			}
		}]
		// +usage=Port the server listens on for HTTP. Default: 8080
		// +ui:label=Port
		port: *8080 | int & >=1 & <=65535
		// +usage=CPU and memory for the server, unless a model sets its own
		// +ui:label=Resources
		resources?: {
			// +usage=What the server is guaranteed
			// +ui:label=Requests
			requests?: #Quantities
			// +usage=The most the server may use
			// +ui:label=Limits
			limits?: #Quantities
		}
		// +usage=Load several models into one server, for runtimes built for it
		// +ui:advanced
		// +ui:label=Multi Model
		multiModel: *false | bool
		// +usage=Keep the runtime but serve no new models with it
		// +ui:advanced
		// +ui:label=Disabled
		disabled: *false | bool
		// +usage=Run the server only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the server's pods tolerate
		// +ui:advanced
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
