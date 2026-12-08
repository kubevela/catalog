package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"regexp"
	"strconv"
	"strings"
)

_install: {
	name:      "envoy-gateway"
	namespace: parameter.namespace
	chart: {
		source:  "gateway-helm"
		repoURL: "oci://docker.io/envoyproxy"
		version: parameter.version
		// The first release to publish its CRDs as envoy-gateway-crds.yaml, which the CRDs Job applies.
		minVersion: "1.4.0"
	}
	// The chart installs no CRDs, so there are none for an installer to delete.
	keepCRDs: true
	// The CRDs Job applies Envoy Gateway's CRDs from its release on every installer: Helm never upgrades crds/, and a
	// Helm release of the CRDs chart passes the 1 MiB Secret Helm stores it in. The Gateway API CRDs come from the same
	// release's install.yaml, where the cluster has none or they are the ones this Job applied: a cluster provider's
	// (k3s's, a cloud's) are left alone. Disabling the addon leaves the CRDs, and every Gateway and route with them.
	crdJob: {
		let Base = "\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(strings.TrimPrefix(parameter.version, "v"))"
		urls: ["\(Base)/envoy-gateway-crds.yaml", for u in _ai.crdURLs {u}]
		script: """
			owner=$(kubectl get crd gateways.gateway.networking.k8s.io --ignore-not-found -o jsonpath='{.metadata.name}|{.metadata.labels.addons\\.oam\\.dev/gateway-api}')
			case "$owner" in
			"" | *"|envoy-gateway")
				\(_hopScript)
				curl -fsSL "$BASE/install.yaml" -o /tmp/install.yaml
				yq 'select(.kind == "CustomResourceDefinition" and (.metadata.name | test("[.]gateway[.]networking[.](x-)?k8s[.]io$"))) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/install.yaml >/tmp/gateway-api-crds.yaml
				kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/gateway-api-crds.yaml
				;;
			*) echo "The cluster's Gateway API CRDs are not this addon's: left as they are" ;;
			esac
			"""
		env: [{name: "BASE", value: Base}, if _hop {name: "HOP_URL", value: strings.TrimSuffix(parameter.gatewayAPIURL, "/")}]
		rules: [if _hop {
			apiGroups: ["apiextensions.k8s.io"]
			resources: ["customresourcedefinitions/status"]
			resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"]
			verbs: ["get", "patch"]
		}, if _hop {
			// kubectl wait watches the CRD it waits on.
			apiGroups: ["apiextensions.k8s.io"]
			resources: ["customresourcedefinitions"]
			resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"]
			verbs: ["watch"]
		}, if _hop {
			apiGroups: ["gateway.networking.k8s.io"]
			resources: ["grpcroutes", "referencegrants"]
			verbs: ["get", "list", "update"]
		}]
	}
	charts: [{
		name:   "envoy-gateway"
		source: "gateway-helm"
		health: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			crds: enabled: *false | _
			// certgen's ServiceAccount, Role, ClusterRole and bindings are Helm hooks, which no installer's uninstall deletes,
			// so Helm deletes them once the install or upgrade hooks succeed, and makes them again for the next.
			certgen: rbac: annotations: "helm.sh/hook-delete-policy": *"before-hook-creation,hook-succeeded" | _
			deployment: {
				replicas: *parameter.replicas | _
				if parameter.resources != _|_ {envoyGateway: resources: *parameter.resources | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
				if parameter.nodeSelector != _|_ {pod: nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {pod: tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {pod: affinity: *parameter.affinity | _}
			}
			if parameter.highAvailability {
				podDisruptionBudget: minAvailable: *1 | _
			}
			if parameter.imageRegistry != _|_ {
				global: imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _
			}
			if parameter.imagePullSecrets != _|_ {
				global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
			// Agent Router reworks the xDS Envoy Gateway translates, through its controller's extension server, and routes
			// to Envoy Gateway's Backends.
			if parameter.aiGateway {
				config: envoyGateway: {
					extensionApis: {enableBackend: *true | _, enableEnvoyPatchPolicy: *true | _}
					extensionManager: {
						hooks: xdsTranslator: {
							translation: {listener: includeAll: *true | _, route: includeAll: *true | _, cluster: includeAll: *true | _, secret: includeAll: *true | _}
							post: *["Translation", "Cluster", "Route"] | _
						}
						service: fqdn: {hostname: *"ai-gateway-controller.\(parameter.namespace).svc.cluster.local" | _, port: *1063 | _}
						if parameter.inferencePools {
							backendResources: *[{group: "inference.networking.k8s.io", kind: "InferencePool", version: "v1"}] | _
						}
					}
				}
			}
		}
	}, if parameter.aiGateway {
		name:   "agent-router"
		source: "ai-gateway-helm"
		// Agent Router is released on a line of its own.
		version: _ai.version
		after: ["envoy-gateway"]
		health: [{resource: {kind: "Deployment", name: "ai-gateway-controller"}, condition: type: "Available"}]
		values: {
			envoyGateway: namespace: *parameter.namespace | _
			controller: {
				replicaCount: *parameter.replicas | _
				if parameter.highAvailability {podDisruptionBudget: enabled: *true | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
				if parameter.imageRegistry != _|_ {
					image: repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/envoyproxy/ai-gateway-controller" | _
				}
				// Argo CD renders the chart without Helm's lookup, which keeps the webhook's certificate and the seeds the
				// same from one render to the next: cert-manager issues the one, and the addon makes the others once.
				if _aiSeeds.on {
					mutatingWebhook: certManager: enable: *true | _
					mcp: sessionEncryption: existingSecret: *_aiSeeds.mcpSession | _
					fileIDEncryption: existingSecret:       *_aiSeeds.fileID | _
				}
			}
			if parameter.imageRegistry != _|_ {
				extProc: image: repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/envoyproxy/ai-gateway-extproc" | _
			}
			if parameter.imagePullSecrets != _|_ {
				global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
		}
	}]

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuse: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}
	if parameter.aiGateway && parameter.chartInstall && len(_ai.problems) > 0 {
		_refuseAgentRouter: "\(_ai.problems[0])": true & false
	}
}

// _ai is Agent Router, installed beside Envoy Gateway with aiGateway.
_ai: {
	let Exact = "^v?([0-9]+)\\.([0-9]+)\\.([0-9]+)$"
	let V = parameter.aiGatewayVersion
	let EG = parameter.version
	version: strings.TrimPrefix(V, "v")
	let Parsed = V =~ Exact
	let Ver = [for x in [if Parsed {regexp.FindSubmatch(Exact, V)[1:4]}, []][0] {strconv.Atoi(x)}]
	let EGVer = [for x in [if EG =~ Exact {regexp.FindSubmatch(Exact, EG)[1:4]}, []][0] {strconv.Atoi(x)}]
	// The oldest Envoy Gateway each Agent Router minor supports, from its compatibility matrix. A newer minor takes the
	// newest floor here until the addon knows its own.
	let Floors = [{minor: 2, eg: [1, 9, 2]}, {minor: 3, eg: [1, 10, 0]}]
	let Applies = [if Parsed for f in Floors if Ver[0] > 1 || Ver[1] >= f.minor {f}]
	let Floor = [if len(Applies) > 0 {Applies[len(Applies)-1].eg}, [1, 9, 2]][0]
	// CUE's && doesn't short-circuit, so each comparison is guarded by a comprehension.
	let Old = [if Parsed {Ver[0] < 1 || (Ver[0] == 1 && Ver[1] < 2)}, false][0]
	let Below = [if len(EGVer) == 3 {EGVer[0] < Floor[0] || (EGVer[0] == Floor[0] && (EGVer[1] < Floor[1] || (EGVer[1] == Floor[1] && EGVer[2] < Floor[2])))}, false][0]
	problems: [
		if !Parsed {"aiGatewayVersion \(V) is not an exact version, such as 1.3.0: the CRDs Job applies one release's CRDs"},
		if Old {"aiGatewayVersion \(V) is older than 1.2.0, the oldest this addon supports"},
		if Parsed && !Old && Below {"Agent Router \(version) needs Envoy Gateway \(Floor[0]).\(Floor[1]).\(Floor[2]) or later, and version is \(EG)"},
	]
	// Agent Router publishes its CRDs untemplated in its CRDs chart's templates, the same six since 1.1.0.
	let Base = "\(strings.TrimSuffix(parameter.aiGatewayCRDsURL, "/"))/v\(version)/manifests/charts/ai-gateway-crds-helm/templates"
	crdURLs: [if parameter.aiGateway if Parsed for c in ["aigatewayroutes", "aiservicebackends", "backendsecuritypolicies", "gatewayconfigs", "mcproutes", "quotapolicies"] {
		"\(Base)/aigateway.envoyproxy.io_\(c).yaml"
	}]
}

// _aiSeeds makes the Secrets holding Agent Router's file ID and MCP session encryption seeds, once, where Argo CD
// installs it. A Job makes them so the seeds never pass through KubeVela, which records what it applies; one already
// there is left as it is. RBAC can't narrow create to a name, so its account may create any Secret in the namespace.
// Disabling the addon leaves them.
_aiSeeds: {
	on:         parameter.chartInstall && parameter.aiGateway && parameter.installWith == "argo"
	fileID:     "agent-router-file-id-seed"
	mcpSession: "agent-router-mcp-session-seed"
	let N = "agent-router-seeds"
	let Script = """
		set -eu
		umask 077
		for s in $SECRETS; do
			if [ -n "$(kubectl get secret "$s" -n "$NAMESPACE" --ignore-not-found -o name)" ]; then
				echo "$NAMESPACE/$s is there: left as it is"
				continue
			fi
			head -c 48 /dev/urandom | base64 | tr -d '\\n' >/tmp/seed
			kubectl create secret generic "$s" -n "$NAMESPACE" --from-file=seed=/tmp/seed >/dev/null
			rm -f /tmp/seed
			echo "made $NAMESPACE/$s"
		done
		"""
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			// Pinned by digest: kubectl.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "NAMESPACE", value: parameter.namespace},
				{name: "SECRETS", value: "\(fileID) \(mcpSession)"},
			]
		}
		traits: [{type: "service-account", properties: name: N}, {
			type: "json-patch"
			properties: operations: [
				// A Job past its backoffLimit stays failed under the same name.
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
	components: [if on {
		name: "\(N)-access"
		type: "k8s-objects"
		// Argo CD makes the namespace as it syncs Envoy Gateway's Application.
		dependsOn: ["envoy-gateway"]
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: N, namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: N, namespace: parameter.namespace}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: [fileID, mcpSession], verbs: ["get"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: N, namespace: parameter.namespace}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
	}, if on {
		// A Job's pod template can't change, so another namespace is another Job.
		Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	}]
}

// v0.1.0's Gateway API CRDs stored GRPCRoutes and ReferenceGrants at v1alpha2, which today's CRDs no longer serve, so
// the API server refuses them until each object is stored again through Gateway API v1.1.0, which serves both.
_hop: _migrate.fromEarlier && parameter.chartInstall && parameter.migration.enabled
_hopScript: [if _hop {"""
	for crd in grpcroutes referencegrants; do
		stored=$(kubectl get crd "$crd.gateway.networking.k8s.io" --ignore-not-found -o jsonpath='{.status.storedVersions}')
		case "$stored" in *v1alpha2*) ;; *) continue ;; esac
		[ -f /tmp/hop.yaml ] || curl -fsSL "$HOP_URL/v1.1.0/experimental-install.yaml" -o /tmp/hop.yaml
		CRD="$crd.gateway.networking.k8s.io" yq 'select(.kind == "CustomResourceDefinition" and .metadata.name == strenv(CRD)) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/hop.yaml >/tmp/hop-crd.yaml
		kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/hop-crd.yaml
		kubectl wait --for condition=Established --timeout=60s "crd/$crd.gateway.networking.k8s.io"
		storage=$(yq '.spec.versions[] | select(.storage) | .name' /tmp/hop-crd.yaml)
		if [ -n "$(kubectl get "$crd.gateway.networking.k8s.io" -A -o name)" ]; then
			kubectl get "$crd.gateway.networking.k8s.io" -A -o json | kubectl replace -f -
		fi
		kubectl patch crd "$crd.gateway.networking.k8s.io" --subresource=status --type=merge -p '{"status":{"storedVersions":["'"$storage"'"]}}'
		echo "Stored every $crd at $storage"
	done
	"""}, ":"][0]

_migrate: {
	topology: "deploy-envoy-gateway"
	// The GatewayClass waits on the chart, so the deploy step applies it too.
	deploy: [for c in _install.components {c.name}, if parameter.chartInstall {_gatewayClass.name}, for c in _aiSeeds.components {c.name}]
	// The migrations take over what v0.1.0 applied as raw manifests, with no chart.
	from: major: 0
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from envoy-gateway v0.1.0, which applied Envoy Gateway's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, recreating the controller, or disable v0.1.0 first and enable this version fresh": true & false
	}
	if _migrate.fromEarlier if parameter.chartInstall if parameter.namespace != "envoy-gateway-system" {
		_refuseNamespace: "envoy-gateway v0.1.0 installed into envoy-gateway-system, and an upgrade takes it over there: leave namespace unset": true & false
	}
	let GatewayAPI = [for n in ["gatewayclasses", "gateways", "grpcroutes", "httproutes", "referencegrants", "tcproutes", "tlsroutes", "udproutes"] {"\(n).gateway.networking.k8s.io"}]
	// The objects the migrations stamp, recreate and delete, by name.
	access: [
		{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ["envoy-gateway-config"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["envoy-gateway"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["envoy-gateway-metrics-service", "gateway-api-admission-server"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["envoy-gateway"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["certgen", "gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["envoy-gateway", "gateway-api-admission-server"], verbs: ["get", "delete"]},
		{apiGroups: ["batch"], resources: ["jobs"], resourceNames: ["gateway-api-admission", "gateway-api-admission-patch"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: ["envoy-gateway-system"], verbs: ["get"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: ["gateway-system"], verbs: ["get", "delete"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: GatewayAPI, verbs: ["get", "patch"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["envoy-gateway-role", "gateway-api-admission", "metrics-reader", "proxy-role"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["envoy-gateway-rolebinding", "gateway-api-admission", "proxy-rolebinding"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["certgen", "infra-manager", "leader-election-role", "gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings"], resourceNames: ["certgen", "infra-manager", "leader-election-rolebinding", "gateway-api-admission"], verbs: ["get", "delete"]},
	]
}

// The GatewayClass Gateways name to be run by this Envoy Gateway, once the controller (or its installer) is in place.
_gatewayClass: {
	name: "envoy-gateway-class"
	type: "k8s-objects"
	dependsOn: ["envoy-gateway"]
	properties: objects: [{
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "GatewayClass"
		metadata: name:       parameter.gatewayClass
		spec: controllerName: "gateway.envoyproxy.io/gatewayclass-controller"
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall {_gatewayClass},
			for c in _aiSeeds.components {c},
			for c in _migrate.components {c},
		]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			// v0.1.0 applied everything as this component. The chart takes over what it renders under the same names; the
			// rest, the Gateway API CRDs and envoy-gateway-system included, must outlive the old revision. Orphan, not
			// strategy never: a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "envoy-gateway-keep-0x"
			properties: rules: [{
				selector: componentNames: ["envoy-gateway-resources"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-envoy-gateway"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
