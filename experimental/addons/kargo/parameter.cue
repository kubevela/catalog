parameter: {
	// +usage=Kargo version, at 1.12.0 or later within major 1: the chart's and its images'. Exact on installWith vela, which pulls the OCI chart by its version; flux and argo also take a range, such as ~1.12.8
	// +ui:label=Kargo Version
	// +ui:placeholder=1.12.8
	version: *"1.12.8" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to the hub alone
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Where Kargo's TLS certificates come from. cert-manager-addon: the cert-manager addon, enabled with this one, issues them. existing-cert-manager: a cert-manager you already run issues them. own-secrets: you create the TLS Secrets kargo-api-cert, kargo-webhooks-server-cert and kargo-external-webhooks-server-cert in the kargo namespace, and kargo-api-ingress-cert with expose ingress, before enabling
	// +ui:label=Certificates
	// +ui:optionLabel=cert-manager-addon:The cert-manager addon
	// +ui:optionLabel=existing-cert-manager:A cert-manager already running
	// +ui:optionLabel=own-secrets:My own TLS Secrets
	certificates: *"cert-manager-addon" | "existing-cert-manager" | "own-secrets"
	if certificates == "own-secrets" {
		// +usage=PEM of the CA that signed kargo-webhooks-server-cert, for the API server to trust Kargo's admission webhooks. Leave empty when a CA the API server already trusts signed it
		// +ui:type=TextArea
		// +ui:label=CA Bundle
		// +ui:placeholder=-----BEGIN CERTIFICATE-----
		caBundle?: =~"^-----BEGIN CERTIFICATE-----"
	}
	// +usage=Sign in to Kargo with the admin account, whose password hash and token signing key come from the Secret adminSecret names
	// +ui:label=Admin Account
	adminAccount: *true | bool
	if adminAccount {
		// +usage=The Secret in vela-system holding the admin account as ADMIN_ACCOUNT_PASSWORD_HASH (bcrypt) and ADMIN_ACCOUNT_TOKEN_SIGNING_KEY, made before or after enabling: by hand or as a kargo-admin Config. The addon copies it into kargo. With none, the addon generates a password in kargo: read it with kubectl get secret kargo-admin-generated -n kargo. A Secret of that name made in kargo by hand is used as it is. Name another Secret to change the password. With secretSource external-secrets, it names the Secret External Secrets keeps in kargo instead
		// +ui:label=Admin Secret
		// +ui:optionsFrom=configs:kargo-admin;scope=shared
		adminSecret: *"kargo-admin" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}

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
	if secretSource == "external-secrets" if adminAccount {
		// +usage=Where the admin account's password hash and token signing key live in the store. External Secrets keeps them in the Secret adminSecret names, in kargo, in place of the copy from the kargo-admin Config
		// +ui:section=Credentials
		// +ui:label=Admin Credentials
		adminCredentials: {
			// +usage=The store's key holding them
			// +ui:label=Key
			// +ui:placeholder=kargo/admin
			key: =~"."
			// +usage=The property within it holding the bcrypt hash of the admin password
			// +ui:label=Password Hash Property
			passwordHashProperty: *"passwordHash" | =~"."
			// +usage=The property within it holding the token signing key, 32 characters or more
			// +ui:label=Token Signing Key Property
			tokenSigningKeyProperty: *"tokenSigningKey" | =~"."
		}
	}
	// +usage=Host name Kargo's UI and API are reached at, for its links and its sign-in redirects
	// +ui:label=Host
	// +ui:placeholder=kargo.example.com
	host: *"localhost" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*(:[0-9]+)?$"
	// +usage=How the UI and API are reached from outside the cluster. cluster-ip: not at all, port-forward to the kargo-api Service. node-port or load-balancer: a Service of that type. ingress: an Ingress for host
	// +ui:label=Expose
	// +ui:optionLabel=cluster-ip:Cluster IP only
	// +ui:optionLabel=node-port:Node port
	// +ui:optionLabel=load-balancer:Load balancer
	// +ui:optionLabel=ingress:Ingress
	expose: *"cluster-ip" | "node-port" | "load-balancer" | "ingress"
	if expose == "ingress" {
		// +usage=The Ingress for the UI and API
		// +ui:label=Ingress
		ingress?: {
			// +usage=IngressClass to use. Default: the cluster's default class
			// +ui:label=Class Name
			// +ui:placeholder=nginx
			className?: string
			// +usage=Annotations on the Ingress, such as your ingress controller reads
			// +ui:label=Annotations
			annotations?: [string]: string
			// +usage=TLS Secret in the kargo namespace serving the Ingress. Default: one the chart's certificate issuer makes
			// +ui:label=TLS Secret
			tlsSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		}
	}
	// +usage=Sign in through an OpenID Connect identity provider, with the claims that make someone an admin, a project creator, a user or a viewer
	// +ui:label=OIDC
	oidc?: {
		// +usage=The identity provider's issuer URL
		// +ui:label=Issuer URL
		// +ui:placeholder=https://login.example.com
		issuerURL: =~"^https://"
		// +usage=Client ID of Kargo's UI at the identity provider
		// +ui:label=Client ID
		clientID: string
		// +usage=Client ID of the kargo CLI, where it differs from the UI's
		// +ui:advanced
		// +ui:label=CLI Client ID
		cliClientID?: string
		// +usage=Scopes to ask for beside openid, profile and email, such as groups. Default: groups
		// +ui:advanced
		// +ui:label=Additional Scopes
		additionalScopes?: [...string]
		// +usage=Claims making someone a Kargo admin, by claim name then values, such as groups: [platform]
		// +ui:label=Admins
		admins?: [string]: [...string]
		// +usage=Claims letting someone create Projects, by claim name then values
		// +ui:label=Project Creators
		projectCreators?: [string]: [...string]
		// +usage=Claims making someone a user of the Projects they are granted, by claim name then values
		// +ui:label=Users
		users?: [string]: [...string]
		// +usage=Claims letting someone read everything, by claim name then values
		// +ui:label=Viewers
		viewers?: [string]: [...string]
	}
	// +usage=Let Kargo update Argo CD Applications in its promotions and read their health. Needs Argo CD running before Kargo starts, or a restart of Kargo after it does
	// +ui:label=Argo CD Integration
	argoCD: *true | bool
	// +usage=Namespace Argo CD runs in
	// +ui:advanced
	// +ui:label=Argo CD Namespace
	argoCDNamespace: *"argocd" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Argo CD's UI, for the links Kargo's UI shows to it
	// +ui:advanced
	// +ui:label=Argo CD URL
	// +ui:placeholder=https://argocd.example.com
	argoCDURL?: =~"^https?://"
	// +usage=Let Stages verify Freight with Argo Rollouts AnalysisTemplates. Needs the Argo Rollouts CRDs
	// +ui:advanced
	// +ui:label=Argo Rollouts Integration
	rollouts: *true | bool
	// +usage=Let Kargo send credentials to Git servers, registries and chart repositories on plain HTTP, such as a Git server in the cluster. Off, it uses credentials over HTTPS only, and a push to an http:// repository fails asking for a username
	// +ui:advanced
	// +ui:label=Credentials over HTTP
	credentialsOverHTTP: *false | bool
	// +usage=Who Kargo commits as in promotions, and the key it signs commits with. Default: Kargo, no-reply@kargo.io, unsigned
	// +ui:advanced
	// +ui:label=Git Client
	gitClient?: {
		// +usage=Commit author name
		// +ui:label=Name
		name?: string
		// +usage=Commit author email
		// +ui:label=Email
		email?: =~"^[^@ ]+@[^@ ]+$"
		// +usage=Secret in the kargo namespace holding a GPG private key, under signingKey, to sign commits with
		// +ui:label=Signing Key Secret
		signingKeySecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
	// +usage=Replicas of the API server and of both webhooks servers
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Add a PodDisruptionBudget to the API server and both webhooks servers, so a drain keeps one running. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose the controllers' and webhooks server's metrics to Prometheus with ServiceMonitors. Needs the Prometheus operator's CRDs
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Keep Kargo's CRDs, and every Project, Warehouse, Stage and Freight with them, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=Keep the kargo-shared-resources and kargo-system-resources namespaces, and the credentials in them, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep Shared Namespaces
	keepSharedNamespaces: *true | bool
	// +usage=How much Kargo logs: ERROR, INFO, DEBUG or TRACE
	// +ui:advanced
	// +ui:label=Log Level
	// +ui:optionLabel=ERROR:Error
	// +ui:optionLabel=INFO:Info
	// +ui:optionLabel=DEBUG:Debug
	// +ui:optionLabel=TRACE:Trace
	logLevel: *"INFO" | "ERROR" | "DEBUG" | "TRACE"
	// +usage=CPU and memory for each Kargo pod: the API server, both controllers, both webhooks servers and the garbage collector. Default: the chart's, none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run Kargo's pods only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Kargo's pods tolerate, so they can run on nodes kept for them
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Tolerations
	// +ui:itemLabel=key
	tolerations?: [...{
		// +usage=Taint key; leave empty with operator Exists to tolerate every taint
		// +ui:label=Key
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
	// +usage=Kubernetes affinity rules for Kargo's pods, as in a pod spec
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
	// +usage=PriorityClass for Kargo's pods
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Kargo's image, and Dex's, from instead of ghcr.io, such as a mirror. The images keep their paths under it, akuity/kargo and dexidp/dex
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the kargo namespace holding the credentials to pull Kargo's images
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
