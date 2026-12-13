package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The shared secret source: each Secret an addon reads, kept by an ExternalSecret from the store in
// parameter.secretStore when parameter.secretSource is external-secrets. Synced from hack/addon-secret-source/, do not
// edit.
//
// An addon sets secrets, under if parameter.secretSource == "external-secrets", one entry per Secret its chart is
// pointed at, each key of the Secret mapped to a remote reference from its own parameters. It adds components to its
// Application, makes the chart's component depend on componentNames, and declares the external-secrets addon as a
// dependency in a scenario on parameter.secretSource.
_secretSource: {
	secrets: [Name=string]: {
		namespace: string
		// data maps each key of the Secret to where its value lives in the store.
		data: [string]: #RemoteRef
		type: *"Opaque" | string
		labels?: [string]: string
	}

	// #RemoteRef is where one value lives: the store's key, and the property within it for a structured secret.
	#RemoteRef: {
		key:       =~"."
		property?: =~"."
		version?:  =~"."
	}

	_on: parameter.secretSource == "external-secrets"
	componentNames: [if _on for n, _ in secrets {"\(n)-secret-source"}]
	components: [if _on for n, s in secrets {
		name: "\(n)-secret-source"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "external-secrets.io/v1"
			kind:       "ExternalSecret"
			metadata: {name: n, namespace: s.namespace}
			spec: {
				secretStoreRef: {name: parameter.secretStore.name, kind: parameter.secretStore.kind}
				refreshInterval: parameter.secretStore.refreshInterval
				target: {
					name: n
					// The Secret goes with the addon: disabling it deletes both.
					creationPolicy: "Owner"
					template: {
						type: s.type
						if s.labels != _|_ {metadata: labels: s.labels}
					}
				}
				data: [for k, r in s.data {secretKey: k, remoteRef: r}]
			}
		}]
	}]
}

// _secretCopy copies a Secret people make in vela-system, by hand or as a Config, into the namespace the chart reads it
// from, so the credentials can be made before the addon is enabled. A Job does the copy so the credentials never pass
// through KubeVela, which records what it applies in the ResourceTracker. Its access: get on that one Secret in
// vela-system, from the addon; get, update and patch on it in the chart's namespace, and create there, as RBAC can't
// narrow create to a name, from a Role the chart makes, since the namespace is the chart's. The copy is owned by that
// Role, so it goes when the chart does. A Secret of that name already there that the Job didn't make is left alone.
//
// #keep leaves the Secret behind when the addon goes, for a key whose loss loses data (an unseal key): it has no
// owner and carries the label addons.oam.dev/keep, and enabling the addon again takes it up as its own. Once it exists,
// copied or generated, it is never written again, so a different Secret made in vela-system later can't replace the
// key the data needs; one with the same data there is a backup, copied back only if this one is lost.
//
// A Secret missing one of #keys isn't copied: the Job says which key is missing and waits. With #generate, when neither
// Secret exists the Job makes one in the chart's namespace instead, from the files #generate.script writes into $OUT,
// one per key; any file not named in #keys, such as the password a hash was made from, goes into <secret>-generated,
// which the chart never reads. Without #keep, a Secret made in vela-system later replaces it once the addon's workflow
// is restarted.
//
// #app names the addon's Application, whose workflow that restart runs; it differs from addon-<#name> where an addon
// makes more than one copy. #chartRole names the chart's Role and its RoleBinding, which own the copy; it differs from
// the access Role's name, <#name>-admin-copy, where the chart's namespace is vela-system.
_secretCopy: {
	#name:      string
	#app:       *"addon-\(#name)" | string
	#chartRole: *N | string
	#namespace: string
	#secret:    string
	#on:        bool
	#keys: [...string]
	#keep: *false | bool
	#generate?: {
		image:  string
		script: string
	}

	let N = "\(#name)-admin-copy"

	// What put writes beyond the name, label and data: an owner, or the keep label.
	let Put = [
		if !#keep {
			says:   "owned by the chart's Role"
			labels: ""
			owner:  ',"ownerReferences":[{"apiVersion":"rbac.authorization.k8s.io/v1","kind":"Role","name":"%s","uid":"%s"}]'
			args:   #""$ROLE" "$uid" "#
		},
		{
			says:   "with no owner, so it outlives the addon"
			labels: ',"addons.oam.dev/keep":"true"'
			owner:  ""
			args:   ""
		},
	][0]

	// The case arms for a Secret already in the chart's namespace: rewritten each run, or, kept, left alone.
	let Held = [
		if !#keep {"none | vela-system | generated) ;;"},
		strings.Join([
			"none) ;;",
			"\tvela-system | generated)",
			"\t\techo \"$NAMESPACE/$SECRET is kept, so it is never replaced. Back it up as $SECRET in vela-system, with the same data: it is copied back only if this one is lost\"",
			"\t\texit 0",
			"\t\t;;",
		], "\n"),
	][0]
	let Made = [if !#keep {""}, "; back it up as $SECRET in vela-system, with the same data, as it is never replaced"][0]
	let Regen = [
		if !#keep {": to set your own, make $SECRET in vela-system and run vela workflow restart \(#app) -n vela-system"},
		" and is kept, so it is never replaced",
	][0]
	let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	let Script = """
		set -eu
		# put NAME LABEL DATA: writes the Secret NAME into the chart's namespace, \(Put.says).
		put() {
			printf '{"apiVersion":"v1","kind":"Secret","type":"Opaque","metadata":{"name":"%s","namespace":"%s","labels":{"addons.oam.dev/copied-from":"%s"\(Put.labels)}\(Put.owner)},"data":%s}' \\
				"$1" "$NAMESPACE" "$2" \(Put.args)"$3" |
				kubectl apply --server-side --force-conflicts --field-manager=kubevela-addon -f - >/dev/null
		}
		while :; do
			label=none
			if l=$(kubectl get secret "$SECRET" -n "$NAMESPACE" -o jsonpath='{.metadata.labels.addons\\.oam\\.dev/copied-from}' 2>/dev/null); then
				label=${l:-hand}
			fi
			case $label in
			\(Held)
			*)
				echo "$NAMESPACE/$SECRET was made by hand: left as it is"
				exit 0
				;;
			esac
			uid=$(kubectl get role "$ROLE" -n "$NAMESPACE" -o jsonpath='{.metadata.uid}' 2>/dev/null || true)
			if data=$(kubectl get secret "$SECRET" -n vela-system -o jsonpath='{.data}' 2>/dev/null) && [ -n "$data" ]; then
				missing=
				for k in $KEYS; do
					printf '%s' "$data" | grep -qF "\\"$k\\":" || missing="$missing $k"
				done
				if [ -n "$missing" ]; then
					echo "vela-system/$SECRET has no key:$missing. Add it, and the copy goes ahead"
					sleep 10
					continue
				elif [ -n "$uid" ]; then
					put "$SECRET" vela-system "$data"
					echo "copied vela-system/$SECRET to $NAMESPACE"
					exit 0
				fi
			elif [ "$label" = generated ]; then
				echo "$NAMESPACE/$SECRET was generated\(Regen)"
				exit 0
			elif [ -n "${OUT:-}" ] && [ -n "$uid" ]; then
				data= extra=
				for f in "$OUT"/*; do
					entry=$(printf '"%s":"%s"' "${f##*/}" "$(base64 <"$f" | tr -d '\\n')")
					if printf ' %s ' "$KEYS" | grep -qF " ${f##*/} "; then
						data="${data:+$data,}$entry"
					else
						extra="${extra:+$extra,}$entry"
					fi
				done
				[ -z "$extra" ] || put "$SECRET-generated" generated "{$extra}"
				put "$SECRET" generated "{$data}"
				echo "generated $NAMESPACE/$SECRET; read it with kubectl get secret $SECRET${extra:+-generated} -n $NAMESPACE\(Made)"
				exit 0
			fi
			echo "waiting for the Secret $SECRET in vela-system, or in $NAMESPACE, and for the chart's Role $ROLE"
			sleep 10
		done
		"""
	let Restricted = {
		allowPrivilegeEscalation: false
		readOnlyRootFilesystem:   true
		capabilities: drop: ["ALL"]
	}
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			// Pinned by digest: kubectl.
			image:   Kubectl
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "SECRET", value: #secret},
				{name: "NAMESPACE", value: #namespace},
				{name: "ROLE", value: #chartRole},
				{name: "KEYS", value: strings.Join(#keys, " ")},
				if #generate != _|_ {name: "OUT", value: "/generated"},
			]
		}
		traits: [{type: "service-account", properties: name: N}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: Restricted},
				{op: "add", path: "/spec/template/spec/volumes", value: [
					{name: "tmp", emptyDir: {}},
					if #generate != _|_ {name: "generated", emptyDir: medium: "Memory"},
				]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [
					{name: "tmp", mountPath: "/tmp"},
					if #generate != _|_ {name: "generated", mountPath: "/generated", readOnly: true},
				]},
				// Generated whether or not it is used, since only the copy can tell.
				if #generate != _|_ {op: "add", path: "/spec/template/spec/initContainers", value: [{
					name:  "generate"
					image: #generate.image
					command: ["sh", "-c", "set -eu\n" + #generate.script]
					env: [{name: "OUT", value: "/generated"}]
					securityContext: Restricted
					volumeMounts: [{name: "generated", mountPath: "/generated"}]
				}]},
			]
		}]
	}

	// The chart's objects: the Role and RoleBinding in its namespace.
	chartObjects: [...{...}]
	components: [...{...}]
	policies: [...{...}]
	if #on {
		chartObjects: [{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: name: #chartRole
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: [#secret, if #generate != _|_ {"\(#secret)-generated"}], verbs: ["get", "update", "patch"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
				{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: [#chartRole], verbs: ["get"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: name: #chartRole
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: #chartRole}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
		components: [{
			name: "\(N)-access"
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: N, namespace: "vela-system"}
			}, {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: N, namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: [#secret], verbs: ["get"]}]
			}, {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: N, namespace: "vela-system"}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
				subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
			}]
		},
			// A Job's pod template can't change, so another Secret is another Job.
			Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"},
		]
		policies: [{
			// Deleting a Job orphans its pods unless told otherwise.
			name: "\(N)-clean-up"
			type: "garbage-collect"
			properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
		}]
	}
}
