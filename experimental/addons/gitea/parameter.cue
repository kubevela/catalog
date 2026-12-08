parameter: {
	// +usage=Gitea chart version: exact, or a range within major 12 at 12.7.0 or later, such as ^12.7.0. A range upgrades Gitea whenever a newer chart in it is published, hence the exact default. Chart 13 is refused: its values differ, and a later addon maps them
	// +ui:label=Gitea Chart Version
	// +ui:optionsFrom=chart:https://dl.gitea.com/charts/gitea
	version: *"12.7.0" | string
	// +usage=Gitea's own version, the image tag. Default: 1.27.3, the last 1.27 release, three security releases past the 1.27.0 chart 12.7.0 ships. Gitea migrates its database on start and refuses one a newer Gitea wrote, so never lower it
	// +ui:advanced
	// +ui:label=Gitea Version
	// +ui:placeholder=1.27.3
	giteaVersion: *"1.27.3" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=Deploy to the named clusters. Default: the hub alone, one Git server for the fleet
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=The Secret in vela-system holding the admin's username and password, made before or after enabling: by hand (kubectl create secret generic gitea-admin -n vela-system --from-literal=username=... --from-literal=password=...) or as a gitea-admin Config. The addon copies it into gitea. With none, the addon generates an admin, gitea_admin with a random password, in gitea: read it with kubectl get secret gitea-admin -n gitea. A Secret of that name made in gitea by hand is used as it is. Naming another one is how to change the admin. With secretSource external-secrets, it names the Secret External Secrets keeps in gitea instead
	// +ui:label=Admin Secret
	// +ui:optionsFrom=configs:gitea-admin;scope=shared
	adminSecret: *"gitea-admin" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=The admin account's email address
	// +ui:label=Admin Email
	adminEmail: *"gitea@local.domain" | =~"^[^@\\s]+@[^@\\s]+$"
	// +usage=How the admin password follows the Secret. keepUpdated: set from the Secret each time Gitea starts, so a password changed in Gitea comes back on the next restart. initialOnlyNoReset: set once, when the account is made. initialOnlyRequireReset: set once, and changed at the first sign-in
	// +ui:advanced
	// +ui:label=Admin Password Mode
	// +ui:optionLabel=keepUpdated:Reset on every start
	// +ui:optionLabel=initialOnlyNoReset:Set once
	// +ui:optionLabel=initialOnlyRequireReset:Set once, change at first sign-in
	adminPasswordMode: *"keepUpdated" | "initialOnlyNoReset" | "initialOnlyRequireReset"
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
		// +usage=Where the admin account's username and password live in the store. External Secrets keeps them in the Secret adminSecret names, in gitea, in place of the copy from the gitea-admin Config
		// +ui:section=Credentials
		// +ui:label=Admin Credentials
		adminCredentials: {
			// +usage=The store's key holding them
			// +ui:label=Key
			// +ui:placeholder=gitea/admin
			key: =~"."
			// +usage=The property within it holding the username
			// +ui:label=Username Property
			usernameProperty: *"username" | =~"."
			// +usage=The property within it holding the password
			// +ui:label=Password Property
			passwordProperty: *"password" | =~"."
		}
	}
	// +usage=Where Gitea keeps its data. sqlite: a file on Gitea's volume, nothing else to run. external: a PostgreSQL, MySQL or SQL Server database you run, set in externalDatabase
	// +ui:label=Database
	// +ui:optionLabel=sqlite:SQLite
	// +ui:optionLabel=external:External
	database: *"sqlite" | "external"
	if database == "external" {
		// +usage=The database Gitea connects to
		// +ui:label=External Database
		externalDatabase?: {
			// +usage=The kind of database
			// +ui:label=Type
			// +ui:optionLabel=postgres:PostgreSQL
			// +ui:optionLabel=mysql:MySQL
			// +ui:optionLabel=mssql:SQL Server
			type: *"postgres" | "mysql" | "mssql"
			// +usage=Host and port of the database
			// +ui:label=Host
			// +ui:placeholder=postgres.db.svc:5432
			host: =~"^[^\\s]+$"
			// +usage=Name of the database
			// +ui:label=Name
			name: *"gitea" | =~"^[^\\s]+$"
			// +usage=User Gitea signs in to the database as
			// +ui:label=User
			user: =~"^[^\\s]+$"
			// +usage=Secret in the gitea namespace holding the user's password, which Gitea reads into its environment, so it never passes through the addon
			// +ui:label=Password Secret
			passwordSecret: {
				// +usage=Name of the Secret
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=Key in the Secret holding the password
				key: *"password" | string
			}
			// +usage=Where the password lives in the store, with secretSource external-secrets, if External Secrets should keep the Secret passwordSecret names. Unset: Gitea reads that Secret as it is
			// +ui:label=Password in the Store
			passwordRemoteRef?: {
				// +usage=The store's key holding it
				// +ui:label=Key
				// +ui:placeholder=gitea/database
				key: =~"."
				// +usage=The property within it holding the password, for a structured secret
				// +ui:label=Property
				property?: =~"."
			}
			// +usage=For PostgreSQL, how Gitea uses TLS to the database: disable, require, verify-ca or verify-full. Default: the driver's
			// +ui:advanced
			// +ui:label=SSL Mode
			// +ui:optionLabel=disable:Disable
			// +ui:optionLabel=require:Require
			// +ui:optionLabel=verify-ca:Verify CA
			// +ui:optionLabel=verify-full:Verify Full
			sslMode?: "disable" | "require" | "verify-ca" | "verify-full"
		}
	}
	// +usage=Gitea's volume, holding repositories, attachments and, on sqlite, the database. Default: a 10Gi claim of the cluster's default StorageClass
	// +ui:label=Persistence
	persistence?: {
		// +usage=Keep data on a PersistentVolumeClaim. Off, it is an emptyDir and goes with the pod
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=Size of the claim the chart makes
		// +ui:label=Size
		// +ui:showWhen=enabled
		size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass of the claim the chart makes. Default: the cluster's
		// +ui:label=Storage Class
		// +ui:showWhen=enabled
		storageClass?: string
		// +usage=An existing claim in the gitea namespace to use instead of making one, which size and storageClass then don't apply to
		// +ui:label=Existing Claim
		// +ui:showWhen=enabled
		existingClaim?: string
	}
	// +usage=Keep the claim the chart made, and every repository on it, when the addon is disabled, on every installer. Off, disabling deletes them
	// +ui:label=Keep Data
	keepData: *true | bool
	// +usage=How Gitea is reached: inside the cluster only (port-forward), on a port of every node, through a load balancer, or an Ingress or Gateway API HTTPRoute for host
	// +ui:label=Expose
	// +ui:optionLabel=port-forward:In the cluster (port-forward)
	// +ui:optionLabel=node-port:Node port
	// +ui:optionLabel=load-balancer:Load balancer
	// +ui:optionLabel=ingress:Ingress
	// +ui:optionLabel=gateway:Gateway API
	// +ui:docs=https://kubevela.io/addons/catalog/gitea/guide#reaching-gitea
	expose: *"port-forward" | "node-port" | "load-balancer" | "ingress" | "gateway"
	if expose == "node-port" {
		// +usage=Node port for Gitea's web and API, from 30000 to 32767. Default: one the cluster picks
		// +ui:label=Node Port
		nodePort?: int & >=30000 & <=32767
	}
	if expose == "ingress" {
		// +usage=The Ingress for host
		// +ui:label=Ingress
		ingress?: {
			// +usage=IngressClass to use. Default: the cluster's default class
			// +ui:label=Class Name
			className?: string
			// +usage=Secret in the gitea namespace holding the TLS certificate for host. With it, Gitea's URLs start https
			// +ui:label=TLS Secret
			tlsSecret?: string
			// +usage=Annotations for the Ingress, such as the cert-manager issuer that makes the TLS Secret
			// +ui:label=Annotations
			annotations?: [string]: string
		}
	}
	if expose == "gateway" {
		// +usage=The HTTPRoute for host
		// +ui:label=Gateway
		gateway: {
			// +usage=The Gateways, or their listeners, the HTTPRoute attaches to
			// +ui:label=Parent Refs
			// +ui:rowKey=name
			// +ui:itemLabel=name
			parentRefs: [...{
				// +usage=Name of the Gateway
				name: string
				// +usage=Namespace of the Gateway. Default: gitea
				namespace?: string
				// +usage=Listener on the Gateway to attach to. Default: every listener that allows it
				// +ui:label=Section Name
				sectionName?: string
			}]
			// +usage=The Gateway terminates TLS for host, so Gitea's URLs start https
			// +ui:label=TLS
			tls: *false | bool
		}
	}
	// +usage=Host name Gitea is reached at, which its clone URLs show. Needed with expose ingress and gateway
	// +ui:label=Host
	// +ui:placeholder=git.example.com
	host?: =~"^[A-Za-z0-9]([-A-Za-z0-9.]*[A-Za-z0-9])?$"
	// +usage=Gitea's public URL, for when the addon's can't be right, such as a port-forward from a laptop (http://localhost:3000/). Default: worked out from expose and host, or the in-cluster URL
	// +ui:advanced
	// +ui:label=Root URL
	// +ui:placeholder=https://git.example.com/
	rootURL?: =~"^https?://"
	// +usage=Gitea's SSH server, for git over SSH. Default: off, as Flux, Argo CD and Kargo all read and write over https
	// +ui:label=SSH
	ssh?: {
		// +usage=Run Gitea's SSH server
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=Type of the SSH Service
		// +ui:label=Service Type
		// +ui:showWhen=enabled
		serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
		// +usage=Node port for SSH, from 30000 to 32767. Default: one the cluster picks
		// +ui:label=Node Port
		// +ui:showWhen=enabled
		// +ui:showWhen=serviceType == "NodePort"
		nodePort?: int & >=30000 & <=32767
	}
	// +usage=Let anyone who reaches Gitea sign up. Off by default, so only the admin makes accounts
	// +ui:label=Open Registration
	registration: *false | bool
	// +usage=Let a git push to a repository that doesn't exist make it, for users and organisations alike
	// +ui:label=Push to Create
	pushToCreate: *false | bool
	// +usage=Hosts Gitea may send webhooks to, such as private for a receiver in the cluster. Default: Gitea's own, external
	// +ui:advanced
	// +ui:label=Webhook Allowed Hosts
	// +ui:docs=https://kubevela.io/addons/catalog/gitea/guide#webhooks-to-receivers-in-the-cluster
	webhookAllowedHosts?: [...string]
	// +usage=Expose Gitea's metrics with a ServiceMonitor. Needs the Prometheus operator's CRDs, or the install fails
	// +ui:advanced
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=How much Gitea logs: Error, Warn, Info or Debug
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"Info" | "Debug" | "Warn" | "Error"
	// +usage=CPU and memory for the Gitea pod. Default: none set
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
	// +usage=Run the Gitea pod only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the Gitea pod tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for the Gitea pod, as in a pod spec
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
	// +usage=PriorityClass for the Gitea pod
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Gitea's image from instead of docker.gitea.com, such as a mirror. The image keeps its path under it, gitea
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the gitea namespace holding the credentials to pull Gitea's image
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
