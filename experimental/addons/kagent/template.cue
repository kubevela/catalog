package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// kagent on Agent Substrate. The agent-substrate addon provides the control plane
// and the shared Postgres in ate-system; this addon adds kagent's database
// identities and connection Secrets, then installs the kagent charts. The static
// objects are components in resources/*.cue (a component cannot create a namespace
// and objects in it, so the namespace is its own component).

_helm: {
	_name:     string
	_chart:    string
	_values:   {...}
	_deps:     [...string]
	_valuesFrom: [...{...}] | *[]
	name:      _name
	type:      "helmchart"
	dependsOn: _deps
	properties: {
		chart: {
			source:  "\(parameter.chartRepo)/\(_chart)"
			version: parameter.chartVersion
		}
		release: {
			name:      _name
			namespace: "kagent"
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
	}
}

// A Job's pod template cannot be changed, and a finished Job is not run again, so the
// name carries a hash of the pod template and the SQL it runs: a change makes a new Job.
_dbSetupSQL: [for o in kagentBase.properties.objects if o.kind == "ConfigMap" && o.metadata.name == "kagent-db-setup-sql" {o.data}]
_dbSetupPod: spec: {
	restartPolicy:      "OnFailure"
	serviceAccountName: "kagent-db-setup"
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
			{ echo 'BEGIN;'; cat /sql/kagent-setup.sql; echo; echo 'COMMIT;'; } | \
			kubectl -n ate-system exec -i "$pod" -c postgresql -- \
			  psql --no-psqlrc --set=ON_ERROR_STOP=1 --username postgres --dbname kagent \
			  --set=kagent_schema=kagent --set=kagent_owner_role=kagent_owner \
			  --set=kagent_owner_user=kagent_owner_user --set=kagent_owner_password= \
			  --set=kagent_readwrite_role=kagent_readwrite \
			  --set=kagent_readwrite_user=kagent_readwrite_user --set=kagent_readwrite_password=
			"""#]
		volumeMounts: [{name: "sql", mountPath: "/sql"}]
	}]
	volumes: [{name: "sql", configMap: name: "kagent-db-setup-sql"}]
}
_dbSetupJob: "kagent-db-setup-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({pod: _dbSetupPod, sql: _dbSetupSQL}))), 0, 8))"

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: components: [
		kagentNamespace,
		kagentBase,
		{
			// Creates kagent's roles, users and schema in the shared database. The SQL
			// is idempotent. Plain k8s-objects Job: see agent-substrate for why. kstatus
			// keeps the component unhealthy, and the kagent chart waiting, until the Job
			// has completed (KubeVela v1.12.0-alpha.4+).
			name: "kagent-db-setup"
			type: "k8s-objects"
			dependsOn: ["kagent-base"]
			properties: kstatus: enabled: true
			properties: objects: [{
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {
					name:      _dbSetupJob
					namespace: "ate-system"
				}
				spec: {
					backoffLimit: 6
					template: _dbSetupPod
				}
			}]
		},
		_helm & {_name: "kagent-crds", _chart: "kagent-crds", _values: {}, _deps: ["kagent-namespace"]},
		_helm & {
			_name: "kagent", _chart: "kagent", _deps: ["kagent-crds", "kagent-db-setup"]
			_values: {
				config: {
					server: grpcReflection: true
					substrate: {
						apiEndpoint: "dns:///api.ate-system.svc:443"
						routerUrl:   "https://atenet-router.ate-system.svc:443"
					}
				}
				controller: substrateClientCertificate: enabled: true
				database: postgres: clientCertificate: enabled: true
				harnesses: enabled: true
				// The chart's default startup probe gives the UI about 4 s. kagent 1.1.0's UI
				// took 8 s on a kind node, and the kubelet restarted it before it listened.
				ui: startupProbe: {
					httpGet: {path: "/health", port: "http"}
					periodSeconds:    2
					failureThreshold: 60
					timeoutSeconds:   2
				}
				providers: {
					default: parameter.defaultProvider
					openAI: {
						config: apiFormat: "responses"
						model: parameter.openAIModel
					}
				}
				substrateWorkerPool: {
					create:      true
					workerImage: parameter.workerImage
				}
			}
			// The model API key comes from a Secret managed outside Git. It is in the
			// Application's namespace: KubeVela reads valuesFrom sources only from there.
			_valuesFrom: [{kind: "Secret", name: parameter.valuesSecret, namespace: "vela-system", key: "values.yaml", optional: true}]
		},
	]
}
