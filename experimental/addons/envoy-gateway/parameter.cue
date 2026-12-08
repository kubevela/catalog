parameter: {
	// +usage=Envoy Gateway version, exact, at 1.4.0 or later: the chart's, and the release whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release
	// +ui:label=Version
	// +ui:placeholder=1.10.0
	version: *"1.10.0" | string
	// +usage=Where the CRDs Job downloads Envoy Gateway's release files, as this URL, then /v and the version, then /envoy-gateway-crds.yaml and /install.yaml. Default: GitHub releases. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://github.com/envoyproxy/gateway/releases/download
	crdsURL: *"https://github.com/envoyproxy/gateway/releases/download" | =~"^https?://"
	// +usage=Where an upgrade from v0.1.0 downloads Gateway API v1.1.0, which v0.1.0's GRPCRoutes and ReferenceGrants pass through to reach the storage versions today's CRDs serve, as this URL, then /v1.1.0/experimental-install.yaml. Default: GitHub releases. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Gateway API URL
	// +ui:placeholder=https://github.com/kubernetes-sigs/gateway-api/releases/download
	gatewayAPIURL: *"https://github.com/kubernetes-sigs/gateway-api/releases/download" | =~"^https?://"
	// +usage=Namespace to install Envoy Gateway into, where it also runs each Gateway's Envoy proxies
	// +ui:label=Namespace
	namespace: *"envoy-gateway-system" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=GatewayClass the addon creates for Envoy Gateway, which Gateways name in gatewayClassName
	// +ui:label=Gateway Class
	gatewayClass: *"envoy-gateway" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Replicas of the Envoy Gateway controller, and of Agent Router's with aiGateway. One leads at a time; the others take over if it goes. Each Gateway's proxies scale on their own
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the Envoy Gateway controller, and Agent Router's with aiGateway, available through node drains, with a PodDisruptionBudget. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=CPU and memory for the Envoy Gateway controller. Default: the chart's, 100m and 256Mi requested, 1024Mi limit. Agent Router's controller takes the values override
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=2
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the Envoy Gateway controller, and Agent Router's, only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the Envoy Gateway controller, and Agent Router's, tolerate, so they can run on nodes kept for them
	// +ui:advanced
	// +ui:section=Pods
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
	// +usage=Kubernetes affinity rules for the Envoy Gateway controller, and Agent Router's, as in a pod spec
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Affinity
	affinity?: {
		// +usage=Nodes the pods may run on
		// +ui:label=Node Affinity
		nodeAffinity?: {
			// +usage=Node rules that must hold; a node matching any one term will do
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: {
				// +usage=Terms, any one of which a node must match
				// +ui:label=Node Selector Terms
				nodeSelectorTerms: [...{
					// +usage=Node labels that must match
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
					// +usage=Node fields that must match, such as metadata.name
					// +ui:label=Match Fields
					matchFields?: [...{
						// +usage=Node field to match, such as metadata.name
						key: string
						// +usage=How the field is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
				}]
			}
			// +usage=Node rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The node rule
				preference: {
					// +usage=Node labels that must match
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
					// +usage=Node fields that must match, such as metadata.name
					// +ui:label=Match Fields
					matchFields?: [...{
						// +usage=Node field to match, such as metadata.name
						key: string
						// +usage=How the field is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
				}
			}]
		}
		// +usage=Pods to run alongside
		// +ui:label=Pod Affinity
		podAffinity?: {
			// +usage=Rules that must hold to schedule a pod
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
						// +usage=Values for In and NotIn
						values?: [...string]
					}]
				}
				// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
				// +ui:label=Topology Key
				topologyKey: string
				// +usage=Namespaces of those pods; leave empty for this pod's own
				namespaces?: [...string]
			}]
			// +usage=Rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				// +ui:label=Rule
				podAffinityTerm: {
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}
			}]
		}
		// +usage=Pods to keep away from, such as other replicas
		// +ui:label=Pod Anti-Affinity
		podAntiAffinity?: {
			// +usage=Rules that must hold to schedule a pod
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
						// +usage=Values for In and NotIn
						values?: [...string]
					}]
				}
				// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
				// +ui:label=Topology Key
				topologyKey: string
				// +usage=Namespaces of those pods; leave empty for this pod's own
				namespaces?: [...string]
			}]
			// +usage=Rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				// +ui:label=Rule
				podAffinityTerm: {
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}
			}]
		}
	}
	// +usage=PriorityClass for the Envoy Gateway controller, and Agent Router's
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Envoy Gateway's images from instead of docker.io, such as a mirror, for the controller, the Envoy proxies and the rate limiter alike, and Agent Router's. The images keep their paths under it, such as envoyproxy/gateway
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets holding the credentials to pull Envoy Gateway's images, for the controller and the Envoy proxies, and Agent Router's
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Install Agent Router, formerly Envoy AI Gateway, beside Envoy Gateway: one OpenAI-compatible endpoint for hosted and self-hosted models and for MCP servers, with the providers' credentials kept on the gateway. Configures Envoy Gateway for it and installs the agent-router definitions. Agent Router 1.3 needs Envoy Gateway 1.10.0 or later
	// +ui:section=Agent Router
	// +ui:label=Agent Router
	aiGateway: *false | bool
	// +usage=Agent Router version, exact, at 1.2.0 or later: its chart's, and the release whose CRDs the addon applies
	// +ui:section=Agent Router
	// +ui:label=Agent Router Version
	// +ui:placeholder=1.3.0
	// +ui:showWhen=aiGateway
	aiGatewayVersion: *"1.3.0" | string
	// +usage=Let routes send to InferencePools, the self-hosted model pools of the Gateway API Inference Extension, such as those KServe's LLMInferenceService makes. Needs the InferencePool CRD on the cluster
	// +ui:advanced
	// +ui:section=Agent Router
	// +ui:label=Inference Pools
	// +ui:showWhen=aiGateway
	inferencePools: *false | bool
	// +usage=Where the CRDs Job downloads Agent Router's CRDs, as this URL, then /v and the version, then /manifests/charts/ai-gateway-crds-helm/templates/ and each CRD's file. Default: the project's GitHub repository. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:section=Agent Router
	// +ui:label=Agent Router CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/theagentrouter/agent-router
	// +ui:showWhen=aiGateway
	aiGatewayCRDsURL: *"https://raw.githubusercontent.com/theagentrouter/agent-router" | =~"^https?://"

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon reinstalls the chart, keeping its CRDs and custom resources; argo to vela is refused, as Helm won't take over what Argo CD applied
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "flux" | "argo"
// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
// +ui:advanced
// +ui:section=Install
// +ui:label=Release Name
releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
// +usage=Install the chart from a mirror of its repository
// +ui:advanced
// +ui:section=Install
// +ui:label=Chart Override
chart?: {
	// +usage=Chart repository to install from instead of the chart's own, such as a mirror
	// +ui:label=Repository URL
	// +ui:placeholder=https://charts.example.com/mirror
	repoURL?: string
}
// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
// +ui:hidden
// +ui:label=Overrides
values?: {...}
	// --- end shared install parameters ---
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: envoy-gateway
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Deletes v0.1.0's gateway-api-admission webhook, which refuses every Gateway, GatewayClass and HTTPRoute write once its server goes. It runs unless switched off here
		// +ui:label=Admission 0.x
		"admission-0x": *true | bool
		// +usage=Deletes what v0.1.0 applied that the chart has no use for and that holds no state, the gateway-system namespace and its admission server included. Leaves the Gateway API CRDs, v0.1.0's two Envoy CRDs and the install namespace. It runs unless switched off here
		// +ui:label=Clean Up 0.x
		"clean-up-0x": *true | bool
		// +usage=Deletes v0.1.0's envoy-gateway Deployment, whose selector the chart changes, so the chart creates it again; Gateways aren't reconciled until it has. It runs unless switched off here
		// +ui:label=Recreate 0.x
		"recreate-0x": *true | bool
		// +usage=Stamps Helm's ownership on v0.1.0's ConfigMap, Service and ServiceAccount, which the chart renders under the same names, and marks its Gateway API CRDs as the addon's, so the CRDs Job upgrades them. It runs unless switched off here
		// +ui:label=Take Over 0.x
		"takeover-0x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
