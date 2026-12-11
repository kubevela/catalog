parameter: {
	// +usage=Datadog Operator chart version, exact or a range within one major such as ~2.33.0, at 2.28.0 or later. A range upgrades the operator whenever a newer chart in it is published
	// +ui:label=Datadog Operator Chart Version
	// +ui:placeholder=2.33.0, or a range such as ~2.33.0
	version: *"2.33.0" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Secret in the datadog namespace, on every cluster, holding your Datadog API key as api-key and application key as app-key. Create it before enabling the addon: the operator and the agent read their keys from it, and the addon never takes a key itself. With secretSource external-secrets, the Secret External Secrets keeps there instead
	// +ui:label=Credentials Secret
	// +ui:placeholder=datadog-secret
	credentialsSecret: *"datadog-secret" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"

	// --- shared secret source parameters: synced from hack/addon-secret-source/parameter.cue, do not edit ---
// +usage=Where the addon's credentials come from: config, a Secret named beside each credential that you make before or after enabling, by hand or as a Config in VelaUX or with vela config create (the default), or external-secrets, synced from a secret store by External Secrets. external-secrets needs the external-secrets addon 1.0.0 or later, and the store on every cluster this addon installs to
// +ui:section=Credentials
// +ui:label=Secret Source
// +ui:optionLabel=config:Secret or Config
// +ui:optionLabel=external-secrets:External Secrets
secretSource: *"config" | "external-secrets"
if secretSource == "external-secrets" {
	// +usage=The store the credentials come from. Each one's remote key is set beside the credential it replaces
	// +ui:section=Credentials
	// +ui:label=Secret Store
	secretStore: {
		// +usage=The store's name
		// +ui:label=Name
		// +ui:placeholder=platform
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=ClusterSecretStore, or a SecretStore in the namespace the credentials go to
		// +ui:label=Kind
		kind: *"ClusterSecretStore" | "SecretStore"
		// +usage=How often External Secrets reads the store again, as a duration such as 1h or 15m. A rotated credential reaches the addon's Secret at the next read
		// +ui:label=Refresh Interval
		refreshInterval: *"1h" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
	}
}
	// --- end shared secret source parameters ---
	if secretSource == "external-secrets" {
		// +usage=Where the Datadog API key lives in the store. External Secrets writes it into credentialsSecret as api-key
		// +ui:section=Credentials
		// +ui:label=API Key
		apiKey: {
			// +usage=The store's key holding it
			// +ui:label=Key
			// +ui:placeholder=datadog/api-key
			key: =~"."
			// +usage=The property within it holding the key, for a structured secret
			// +ui:label=Property
			property?: =~"."
		}
		// +usage=Where the Datadog application key lives in the store. External Secrets writes it into credentialsSecret as app-key
		// +ui:section=Credentials
		// +ui:label=Application Key
		appKey: {
			// +usage=The store's key holding it
			// +ui:label=Key
			// +ui:placeholder=datadog/app-key
			key: =~"."
			// +usage=The property within it holding the key, for a structured secret
			// +ui:label=Property
			property?: =~"."
		}
	}
	// +usage=The Datadog site your organisation is on, as in the address you sign in at: datadoghq.com (US1), us3.datadoghq.com, us5.datadoghq.com, datadoghq.eu (EU1), ap1.datadoghq.com, ap2.datadoghq.com, uk1.datadoghq.com, ddog-gov.com (US1-FED) or us2.ddog-gov.com
	// +ui:label=Site
	site: *"datadoghq.com" | "us3.datadoghq.com" | "us5.datadoghq.com" | "datadoghq.eu" | "ap1.datadoghq.com" | "ap2.datadoghq.com" | "uk1.datadoghq.com" | "ddog-gov.com" | "us2.ddog-gov.com"
	// +usage=Name the cluster reports to Datadog as: lowercase letters, digits, dots and hyphens, starting with a letter. On EKS, GKE and AKS the Cluster Agent finds it, so it may stay empty there; set it on any other cluster that uses features.autoscaling, or the Cluster Agent fails to start. One name covers every cluster the addon deploys to
	// +ui:label=Cluster Name
	clusterName?: =~"^[a-z]([-a-z0-9.]*[a-z0-9])?$" & =~"^.{1,80}$"
	// +usage=Make a DatadogAgent named datadog in the datadog namespace, which the operator turns into the node agent on every node and the Cluster Agent. Set false to write your own
	// +ui:label=Datadog Agent
	agent: *true | bool
	// +usage=What the agent collects and does. Every other feature is in agentSpec
	// +ui:label=Features
	features: {
		// +usage=Receive traces from instrumented applications
		// +ui:label=APM
		apm: *true | bool
		// +usage=Collect every container's logs
		// +ui:label=Logs
		logs: *true | bool
		// +usage=Collect live processes
		// +ui:advanced
		// +ui:label=Processes
		processes: *false | bool
		// +usage=Cloud Network Monitoring: traffic between services, from the system probe, which runs privileged
		// +ui:advanced
		// +ui:label=Network Monitoring
		networkMonitoring: *false | bool
		// +usage=Universal Service Monitoring: request rates, errors and latency of every service without instrumenting it, from the system probe, which runs privileged
		// +ui:advanced
		// +ui:label=Service Monitoring
		serviceMonitoring: *false | bool
		// +usage=Datadog's admission controller, which injects DD_ variables, tracing libraries and the agent's socket into pods that ask for them, through the datadog-operator/v1alpha1/service and instrumentation traits
		// +ui:label=Admission Controller
		admissionController: *true | bool
		// +usage=Run cluster checks, such as checks on Services or databases outside the cluster, from the Cluster Agent
		// +ui:label=Cluster Checks
		clusterChecks: *true | bool
		// +usage=Serve Datadog metrics to HorizontalPodAutoscalers through the external metrics API, from DatadogMetrics, as the datadog-operator/v1alpha1/metric component writes them
		// +ui:advanced
		// +ui:label=External Metrics
		externalMetrics: *false | bool
		// +usage=Datadog Kubernetes Autoscaling for workloads, which the datadog-operator/v1alpha1/autoscaler trait uses. Turns on the admission controller. Needs clusterName except on EKS, GKE and AKS: without a cluster name the Cluster Agent fails to start
		// +ui:advanced
		// +ui:label=Autoscaling
		autoscaling: *false | bool
		// +usage=Scrape every pod carrying prometheus.io/scrape: "true", at prometheus.io/port and prometheus.io/path, as many charts already annotate theirs. Each metric scraped is a Datadog custom metric. For one workload's endpoint, the datadog-operator/v1alpha1/instrumentation trait's openmetrics names the metrics to keep
		// +ui:advanced
		// +ui:label=Prometheus Scrape
		prometheusScrape: *false | bool
	}
	// +usage=More of the DatadogAgent's spec, merged over what the parameters above set, and winning: other features, overrides per component (nodeAgent, clusterAgent, clusterChecksRunner) and global settings, as Datadog documents for DatadogAgent v2alpha1. Keys are refused under global.credentials: use credentialsSecret
	// +ui:advanced
	// +ui:type=YAML
	// +ui:label=Agent Spec
	agentSpec?: {...}
	// +usage=Which of the operator's controllers that write to Datadog's API run. Each needs the application key in credentialsSecret, with the scopes to write what it manages. Off, as in the chart; the CRDs install either way, so the definitions apply and wait
	// +ui:label=API Resources
	apiResources: {
		// +usage=Reconcile DatadogMonitors, as the datadog-operator/v1alpha1/monitor component and monitors trait write them
		// +ui:label=Monitors
		monitors: *false | bool
		// +usage=Reconcile DatadogSLOs, as the datadog-operator/v1alpha1/slo component and slos trait write them
		// +ui:label=SLOs
		slos: *false | bool
		// +usage=Reconcile DatadogDashboards, as the datadog-operator/v1alpha1/dashboard component writes them
		// +ui:label=Dashboards
		dashboards: *false | bool
		// +usage=Apply DatadogAgentProfiles, as the datadog-operator/v1alpha1/agent-profile component writes them
		// +ui:label=Agent Profiles
		agentProfiles: *false | bool
		// +usage=Reconcile DatadogGenericResources, which the synthetic tests, catalog, downtime, SLO correction, notification rule and notebook definitions write
		// +ui:label=Generic Resources
		genericResources: *false | bool
	}
	// +usage=Namespaces the operator reconciles Datadog resources in. Default: every namespace
	// +ui:advanced
	// +ui:label=Watch Namespaces
	watchNamespaces?: [...string]
	// +usage=Replicas of the Datadog Operator. One leads at a time; above one, the chart adds a PodDisruptionBudget
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the Datadog CRDs, and so every DatadogAgent, monitor and other resource in them, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=How much the Datadog Operator logs: debug, info, error, panic or fatal
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "error" | "panic" | "fatal"
	// +usage=CPU and memory for the Datadog Operator. Default: none set, as in the chart, which suggests 100m and 128Mi for each
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the Datadog Operator only on nodes with these labels, beside the chart's kubernetes.io/os: linux
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the Datadog Operator tolerates, so it can run on nodes kept for it. The agent's own go in agentSpec, under override.nodeAgent.tolerations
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
	// +usage=Kubernetes affinity rules for the Datadog Operator, as in a pod spec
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
	// +usage=PriorityClass for the Datadog Operator
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Datadog's images from instead of registry.datadoghq.com, such as a mirror: the operator's, as operator under it, and the agent's, as agent and cluster-agent under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the datadog namespace holding the credentials to pull the Datadog Operator's image. The agent's go in agentSpec, under override.nodeAgent.image.pullSecrets and the like
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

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
}
