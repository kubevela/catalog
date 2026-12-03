parameter: {
	// +usage=Namespace to install KEDA into. Upgrading from keda 2.x, set kube-system, where 2.x installed it: Helm can't move a release to another namespace
	// +ui:label=Namespace
	namespace: *"keda" | string
	// +usage=KEDA chart version, exact or a range within one major such as ~2.21.0, at 2.20.0 or later. A range upgrades KEDA whenever a newer chart in it is published. KEDA 2.21 needs Kubernetes 1.34 or later, 2.20 needs 1.33
	// +ui:label=KEDA Chart Version
	// +ui:optionsFrom=chart:https://kedacore.github.io/charts/keda
	// +ui:placeholder=2.21.1, or a range such as ~2.21.0
	version: *"2.21.1" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]

	// 2.x parameters, ignored: vela addon upgrade carries them forward and cannot unset one.
	// +usage=Ignored since 3.0.0. The chart's CRDs are always upgraded with it, and kept unless keepCRDs is false
	// +ui:hidden
	// +ui:label=Upgrade CRD
	upgradeCRD?: bool

	// +usage=Replicas of the KEDA operator and of its admission webhooks. One operator leads at a time; more only shorten a failover. The metrics server stays at one, as KEDA supports
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the operator and the webhooks available through node drains, with a PodDisruptionBudget each. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose the operator's, metrics server's and webhooks' metrics to Prometheus with a ServiceMonitor each. Needs the Prometheus operator's CRDs
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Keep KEDA's CRDs, and so every ScaledObject, ScaledJob and TriggerAuthentication, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=Install KEDA's HTTP add-on too, which scales HTTP services on their traffic, down to zero and back, through its interceptor proxy. Used by the keda/v1alpha1/http-autoscaler trait. The add-on is experimental upstream
	// +ui:label=HTTP Add-on
	httpAddon: *false | bool
	if httpAddon {
		// +usage=HTTP add-on chart version, exact, at 0.14.0 or later: its releases are numbered apart from KEDA's
		// +ui:label=HTTP Add-on Chart Version
		// +ui:optionsFrom=chart:https://kedacore.github.io/charts/keda-add-ons-http
		// +ui:placeholder=0.16.0
		httpAddonVersion: *"0.16.0" | =~"^0\\.(1[4-9]|[2-9][0-9])\\.[0-9]+$"
	}

	// +usage=Namespaces KEDA watches for ScaledObjects and ScaledJobs, one or a comma-separated list. Leave empty to watch every namespace
	// +ui:advanced
	// +ui:section=KEDA
	// +ui:label=Watch Namespace
	// +ui:placeholder=shop,orders
	watchNamespace?: string
	// +usage=Let the operator and the metrics server read Secrets in KEDA's own namespace only. A TriggerAuthentication's Secrets must then live there, so only ClusterTriggerAuthentications can use Secrets
	// +ui:advanced
	// +ui:section=KEDA
	// +ui:label=Restrict Secret Access
	restrictSecretAccess: *false | bool
	// +usage=ServiceAccounts KEDA may mint tokens for, each with the one audience its endpoint accepts: for a vault trigger-auth naming a ServiceAccount, or boundServiceAccountTokens. KEDA 2.21 and later refuse a token for any other
	// +ui:advanced
	// +ui:section=KEDA
	// +ui:label=Token Audiences
	// +ui:rowKey=name
	// +ui:itemLabel=name
	tokenAudiences?: [...{
		// +usage=The ServiceAccount
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Its namespace
		// +ui:label=Namespace
		namespace: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The audience its endpoint accepts, such as vault. Never one the Kubernetes API server accepts
		// +ui:label=Audience
		audience: =~"."
	}]
	// +usage=Cloud identity for KEDA's own ServiceAccount, which TriggerAuthentications with podIdentity then use to reach the cloud's queues and metrics. Set one or more: one ServiceAccount can carry each cloud's
	// +ui:advanced
	// +ui:section=KEDA
	// +ui:label=Pod Identity
	podIdentity?: {
		// +usage=AWS IAM Roles for Service Accounts (IRSA)
		// +ui:label=AWS
		aws?: {
			// +usage=The IAM role KEDA assumes
			// +ui:label=Role ARN
			// +ui:placeholder=arn:aws:iam::111122223333:role/keda
			roleArn: =~"^arn:"
		}
		// +usage=Azure Workload Identity
		// +ui:label=Azure Workload Identity
		azureWorkload?: {
			// +usage=Client ID of the managed identity or app registration KEDA signs in as
			// +ui:label=Client ID
			clientId: =~"^[0-9a-fA-F-]{36}$"
			// +usage=Tenant ID of the directory it belongs to
			// +ui:label=Tenant ID
			tenantId: =~"^[0-9a-fA-F-]{36}$"
		}
		// +usage=GCP Workload Identity
		// +ui:label=GCP
		gcp?: {
			// +usage=The IAM service account KEDA acts as
			// +ui:label=Service Account
			// +ui:placeholder=keda@my-project.iam.gserviceaccount.com
			serviceAccount: =~"@.+\\.iam\\.gserviceaccount\\.com$"
		}
	}
	// +usage=How much KEDA's pods log: info, debug or error
	// +ui:advanced
	// +ui:section=KEDA
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "error"

	// +usage=CPU and memory for each KEDA pod
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each pod is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each pod may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run KEDA only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints KEDA's pods tolerate, so they can run on nodes kept for them
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Tolerations
	// +ui:itemLabel=key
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
	// +usage=Kubernetes affinity rules for KEDA's pods, as in a pod spec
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
					// +ui:itemLabel=key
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
					// +ui:itemLabel=key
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
					// +ui:itemLabel=key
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
					// +ui:itemLabel=key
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
			// +ui:itemLabel=topologyKey
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					// +ui:itemLabel=key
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
						// +ui:itemLabel=key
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
			// +ui:itemLabel=topologyKey
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					// +ui:itemLabel=key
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
						// +ui:itemLabel=key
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
	// +usage=PriorityClass for KEDA's pods
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull KEDA's images from instead of ghcr.io, such as a mirror
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in KEDA's namespace holding the credentials to pull its images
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
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: keda
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Takes over the release the 2.x addon installed with Flux, so the chart upgrades it in place, by suspending the 2.x HelmRelease and recording its release
		// +ui:label=Take Over 2.x
		"takeover-2x"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
