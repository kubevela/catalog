parameter: {
	// +usage=External Secrets Operator version, exact, at 2.7.0 or later within 2: the chart's, its image's, and the release whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release. ESO supports only its newest minor and asks for upgrades one minor at a time
	// +ui:label=External Secrets Version
	// +ui:placeholder=2.15.0
	// +ui:optionsFrom=chart:https://charts.external-secrets.io/external-secrets
	version: *"2.15.0" | string
	// +usage=Where the CRDs Job downloads ESO's CRDs, as this URL, then /v and the version, then /deploy/crds/bundle.yaml. Default: the external-secrets repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/external-secrets/external-secrets
	crdsURL: *"https://raw.githubusercontent.com/external-secrets/external-secrets" | =~"^https?://"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster: stores and the Secrets they write are per cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Who issues the webhook's serving certificate. built-in: ESO's own cert-controller, which needs nothing else. cert-manager: a cert-manager Certificate from the issuer named, which needs the cert-manager addon 3.0.0 or later
	// +ui:label=Webhook Certificates
	// +ui:optionLabel=built-in:Built-in (ESO's cert-controller)
	// +ui:optionLabel=cert-manager:cert-manager
	certificates: *"built-in" | "cert-manager"
	if certificates == "cert-manager" {
		// +usage=The cert-manager issuer that signs the webhook's certificate
		// +ui:label=Issuer
		issuer: {
			// +usage=The issuer's name
			// +ui:label=Name
			// +ui:placeholder=selfsigned
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=ClusterIssuer, or an Issuer in the external-secrets namespace
			// +ui:label=Kind
			kind: *"ClusterIssuer" | "Issuer"
		}
	}
	// +usage=A cloud identity for the controller's ServiceAccount, so stores on that cloud sign in with no credentials of their own: one of aws, azureWorkload or gcp
	// +ui:label=Pod Identity
	// +ui:oneOf
	podIdentity?: close({
		// +usage=AWS IAM Roles for Service Accounts (IRSA)
		// +ui:label=AWS
		aws: {
			// +usage=The IAM role the controller assumes
			// +ui:label=Role ARN
			// +ui:placeholder=arn:aws:iam::111122223333:role/external-secrets
			roleArn: =~"^arn:"
		}
	}) | close({
		// +usage=Azure Workload Identity
		// +ui:label=Azure Workload Identity
		azureWorkload: {
			// +usage=Client ID of the managed identity or app registration the controller signs in as
			// +ui:label=Client ID
			clientId: =~"^[0-9a-fA-F-]{36}$"
		}
	}) | close({
		// +usage=GKE Workload Identity
		// +ui:label=GCP
		gcp: {
			// +usage=The Google service account the controller acts as
			// +ui:label=Service Account
			// +ui:placeholder=external-secrets@my-project.iam.gserviceaccount.com
			serviceAccount: =~"@.+\\.iam\\.gserviceaccount\\.com$"
		}
	})
	// +usage=Replicas of the controller, the webhook and the cert-controller each. More than one elects a leader, so one reconciles at a time
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget for each, keeping one pod up while nodes drain. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=ServiceMonitors for Prometheus to scrape the controller, the webhook and the cert-controller. Needs the Prometheus operator's CRDs; without them the chart leaves them out
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=What the API server does with a store or ExternalSecret while the webhook can't answer. Fail: refuses it, deletes included. Ignore: lets it through unchecked
	// +ui:advanced
	// +ui:label=Webhook Failure Policy
	webhookFailurePolicy: *"Fail" | "Ignore"
	// +usage=How many ExternalSecrets the controller reconciles at once
	// +ui:advanced
	// +ui:label=Concurrent
	concurrent: *1 | int & >=1
	// +usage=How much ESO's pods log: info, debug, warn or error
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "warn" | "error"
	// +usage=CPU and memory for the controller. The webhook and cert-controller keep the chart's, none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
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
		// +usage=The most it may use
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
	// +usage=Run ESO's pods only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints ESO's pods tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for ESO's pods, as in a pod spec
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
	// +usage=PriorityClass for ESO's pods
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull the image from instead of ghcr.io, such as a mirror. The image keeps its path under it, external-secrets/external-secrets
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the install namespace holding the credentials to pull the image
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=The image's flavour: distroless (the default), ubi (Red Hat UBI) or ubi-boringssl (FIPS-validated crypto)
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Flavour
	// +ui:optionLabel=distroless:Distroless
	// +ui:optionLabel=ubi:Red Hat UBI
	// +ui:optionLabel=ubi-boringssl:Red Hat UBI with BoringSSL (FIPS)
	imageFlavour: *"distroless" | "ubi" | "ubi-boringssl"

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
