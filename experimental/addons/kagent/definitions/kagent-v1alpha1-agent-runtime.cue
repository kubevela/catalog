"kagent-v1alpha1-agent-runtime": {
	type:        "trait"
	description: "Runs a kagent agent's pods with an identity of their own, environment from Secrets, replicas, resources and node placement."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-agent-runtime"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "agent-runtime"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		// The type kagent/v1alpha1/agent declares (see there); the template refuses any other workload.
		appliesToWorkloads: ["autodetects.core.oam.dev"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the Agent it patches, so the agent's health is on its component.
		status: {
			customStatus: #"""
				import "strings"
				_env: *len(parameter.secretEnv) | 0
				_parts: [
					if parameter.serviceAccountName != _|_ {"service account \(parameter.serviceAccountName)"},
					if parameter.serviceAccount != _|_ {"its own service account, annotated"},
					if parameter.replicas != _|_ {"\(parameter.replicas) replica\([if parameter.replicas != 1 {"s"}, ""][0])"},
					if parameter.resources != _|_ {"resources set"},
					if parameter.nodeSelector != _|_ || parameter.tolerations != _|_ {"node placement"},
					if _env > 0 {"\(_env) env from a Secret"},
					if parameter.imagePullSecrets != _|_ {"pull secrets"},
				]
				message: "Runs with \(strings.Join(_parts, ", "))"
				"""#
			details: #"""
				// kagent names an agent's own service account after the agent.
				serviceAccount: *parameter.serviceAccountName | context.name
				"""#
		}
	}
}

template: {
	_set: [for k in ["replicas", "resources", "nodeSelector", "tolerations", "serviceAccountName", "serviceAccount", "secretEnv", "imagePullSecrets"] if parameter[k] != _|_ {k}]

	errs: [
		if context.output.kind != "Agent" {
			"kagent/v1alpha1/agent-runtime runs a kagent/v1alpha1/agent component, and this one renders a \(context.output.kind)"
		},
		if len(_set) == 0 {
			"set at least one of replicas, resources, nodeSelector, tolerations, serviceAccountName, serviceAccount, secretEnv or imagePullSecrets"
		},
		if parameter.serviceAccountName != _|_ && parameter.serviceAccount != _|_ {
			"serviceAccountName and serviceAccount are two ways to give the agent its identity: choose one"
		},
		if context.output.spec.declarative.deployment != _|_ {
			"this agent has a runtime from another kagent/v1alpha1/agent-runtime trait already: put it in one"
		},
	]

	patch: spec: declarative: deployment: {
		if parameter.replicas != _|_ {replicas: parameter.replicas}
		if parameter.resources != _|_ {resources: parameter.resources}
		if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		if parameter.serviceAccountName != _|_ {serviceAccountName: parameter.serviceAccountName}
		if parameter.serviceAccount != _|_ {serviceAccountConfig: annotations: parameter.serviceAccount.annotations}
		if parameter.secretEnv != _|_ {
			env: [for e in parameter.secretEnv {name: e.name, valueFrom: secretKeyRef: {name: e.secret.name, key: e.secret.key}}]
		}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
	}

	parameter: {
		// +usage=An existing ServiceAccount in this namespace for the agent's pods, such as one bound to a cloud role. Default: one kagent makes, named after the agent, with no RBAC
		// +ui:label=Service Account Name
		serviceAccountName?: string
		// +usage=Annotations for the ServiceAccount kagent makes for the agent, such as eks.amazonaws.com/role-arn for a cloud role
		// +ui:label=Service Account
		serviceAccount?: {
			// +usage=Annotations on the ServiceAccount
			// +ui:label=Annotations
			annotations: [string]: string
		}
		// +usage=Environment variables, each read from a Secret in this namespace
		// +ui:label=Secret Env
		// +ui:rowKey=name
		secretEnv?: [...close({
			// +usage=Variable name
			// +ui:label=Name
			name: string
			// +usage=Secret key holding the value
			// +ui:label=Secret
			secret: {
				// +usage=Name of the Secret
				// +ui:label=Name
				name: string
				// +usage=Key in the Secret
				// +ui:label=Key
				key: string
			}
		})]
		// +usage=Replicas of the agent
		// +ui:label=Replicas
		replicas?: int & >=1
		// +usage=CPU and memory for the agent's pod
		// +ui:label=Resources
		resources?: {
			// +usage=What the pod is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=100m
				// +ui:label=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=256Mi
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most the pod may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=1
				// +ui:label=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=512Mi
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Run the agent only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the agent's pods tolerate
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
		// +usage=Secrets in this namespace holding the credentials to pull the agent's image
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
	}
}
