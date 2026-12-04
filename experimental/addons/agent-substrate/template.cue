package main

// Agent Substrate, installed in dependency order. The static objects (namespaces,
// RBAC, scripts, the shared Postgres) are components defined in resources/*.cue.
// They are not YAML files because KubeVela dry-runs every object of a component
// before applying any: a component cannot create a namespace and objects in it.

_ate:     "ate-system"
_podcert: "podcertificate-controller-system"

_helm: {
	_name:    string
	_chart:   string
	_ns:      string
	_values:  {...}
	_deps:    [...string]
	_health:  [...{...}] | *[]
	_valuesFrom: [...{...}] | *[]
	name:     _name
	type:     "helmchart"
	dependsOn: _deps
	properties: {
		chart: {
			source:  "\(parameter.chartRepo)/\(_chart)"
			version: parameter.chartVersion
		}
		release: {
			name:      _name
			namespace: _ns
		}
		options: {
			wait:            true
			timeout:         "10m"
			createNamespace: false
		}
		values: _values
		if len(_valuesFrom) > 0 {
			valuesFrom: _valuesFrom
		}
		if len(_health) > 0 {
			healthStatus: _health
		}
	}
}

_commonValues: {
	ateApi: authorization: bootstrapOwners: parameter.bootstrapOwners
	atenetRouter: ingressAllowedSPIFFEIDs: parameter.ingressAllowedSPIFFEIDs
	credentialProvider: namespacePolicies: parameter.credentialNamespaces
	preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy"]
}

_scriptsVolume: [{name: "scripts", configMap: name: "substrate-bootstrap-scripts"}, {name: "out", emptyDir: {}}]
_scriptsMounts: [{name: "scripts", mountPath: "/scripts"}, {name: "out", mountPath: "/out"}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: components: [
		namespaces,
		bootstrapBase,
		postgresSetupBase,
		{
			// Generates the certificate authorities and signing keys once and keeps
			// the ones that already exist, so reruns and upgrades do not rotate them.
			// Plain k8s-objects, not a custom Job type: an addon cannot use its own
			// definitions in its own Application. Later components wait through Helm's
			// wait, and pods mounting these Secrets retry until the Job has made them.
			name: "substrate-bootstrap"
			type: "k8s-objects"
			dependsOn: ["substrate-bootstrap-base"]
			properties: objects: [{
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {
					name:      "substrate-bootstrap-2"
					namespace: _ate
				}
				spec: {
					backoffLimit: 6
					template: spec: {
						restartPolicy:      "OnFailure"
						serviceAccountName: "substrate-bootstrap"
						initContainers: [{
							name:  "generate"
							image: parameter.opensslImage
							command: ["sh", "/scripts/gen-pools.sh"]
							env: [{name: "OUT", value: "/out"}]
							volumeMounts: _scriptsMounts
						}]
						containers: [{
							name:  "apply"
							image: parameter.kubectlImage
							command: ["sh", "/scripts/apply-pools.sh"]
							env: [{name: "OUT", value: "/out"}]
							volumeMounts: _scriptsMounts
						}]
						volumes: _scriptsVolume
					}
				}
			}]
		},
		_helm & {_name: "substrate-crds", _chart: "substrate-crds", _ns: _ate, _values: {}, _deps: ["substrate-bootstrap"]},
		_helm & {
			_name: "substrate-podcert", _chart: "substrate-podcert", _ns: _podcert, _deps: ["substrate-crds"]
			_values: postgresClients: parameter.databaseClients
		},
		{
			name: "postgres-setup"
			type: "k8s-objects"
			dependsOn: ["substrate-podcert", "postgres", "postgres-setup-base"]
			properties: objects: [{
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {
					name:      "postgres-setup-2"
					namespace: _ate
				}
				spec: {
					backoffLimit: 6
					template: spec: {
						restartPolicy:      "OnFailure"
						serviceAccountName: "postgres-setup"
						containers: [{
							name:  "setup"
							image: parameter.kubectlImage
							command: ["sh", "-c", #"""
								set -eu
								# The Role only allows get and exec on this one pod.
								pod=kagent-postgresql-0
								tries=0
								until [ "$(kubectl -n ate-system get pod "$pod" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" = True ]; do
								  tries=$((tries + 1))
								  [ "$tries" -le 150 ] || { echo "$pod is not ready after 5m" >&2; exit 1; }
								  sleep 2
								done
								{ echo 'BEGIN;'; cat /sql/substrate-setup.sql; echo; echo 'COMMIT;'; } | \
								kubectl -n ate-system exec -i "$pod" -c postgresql -- \
								  psql --no-psqlrc --set=ON_ERROR_STOP=1 --username postgres --dbname kagent \
								  --set=substrate_schema=substrate --set=substrate_owner_role=substrate_owner \
								  --set=substrate_owner_user=substrate_owner_user --set=substrate_owner_password= \
								  --set=substrate_readwrite_role=substrate_readwrite \
								  --set=substrate_readwrite_user=substrate_readwrite_user --set=substrate_readwrite_password=
								"""#]
							volumeMounts: [{name: "sql", mountPath: "/sql"}]
						}]
						volumes: [{name: "sql", configMap: name: "postgres-setup-sql"}]
					}
				}
			}]
		},
		postgres,
		{
			// The chart's own postgres policy selects app=postgres on a port named
			// postgres, which the shared database does not use. This admits the API
			// server, and namespaces labelled ate.dev/database-access=true (kagent).
			name: "postgres-network-policy"
			type: "k8s-objects"
			dependsOn: ["namespaces"]
			properties: objects: [{
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {
					name:      "shared-postgres"
					namespace: _ate
				}
				spec: {
					podSelector: matchLabels: "app.kubernetes.io/component": "database"
					policyTypes: ["Ingress"]
					ingress: [{
						from: [
							{podSelector: matchLabels: app: "ate-api-server"},
							{namespaceSelector: matchLabels: "ate.dev/database-access": "true"},
						]
						ports: [{port: 5432, protocol: "TCP"}]
					}]
				}
			}]
		},
		_helm & {
			_name: "substrate-atelet", _chart: "substrate-atelet", _ns: _ate, _deps: ["substrate-podcert"]
			_values: _commonValues & {
				objectStore: {
					backend:           "s3"
					credentialsSecret: "kagent-rustfs-credentials"
					endpoint:          "http://rustfs.ate-system.svc:9000"
					pathStyle:         true
					region:            "us-east-1"
				}
				// atelet pulls actor and skill images itself. Without the node's kubelet
				// credential provider it has no registry credentials, and a private
				// image fails with "could not pull image".
				if parameter.imageCredentialProviderBinDir != "" && parameter.imageCredentialProviderConfig != "" {
					atelet: {
						imageCredentialProviderBinDir: parameter.imageCredentialProviderBinDir
						imageCredentialProviderConfig: parameter.imageCredentialProviderConfig
					}
				}
			}
		},
		_helm & {
			_name: "substrate", _chart: "substrate", _ns: _ate, _deps: ["substrate-atelet", "postgres-setup"]
			_values: _commonValues & {
				atelet: enabled: false
				postgres: clientCertificates: enabled: true
			}
			// rustfs.accessKey and rustfs.secretKey, written by the bootstrap Job. KubeVela
			// reads valuesFrom sources only from the Application's namespace.
			_valuesFrom: [{kind: "Secret", name: "substrate-rustfs-values", namespace: "vela-system"}]
			_health: [
				{resource: {kind: "Deployment", name: "ate-api-server"}, condition: type: "Available"},
				{resource: {kind: "Deployment", name: "ate-controller"}, condition: type: "Available"},
			]
		},
	]
}
