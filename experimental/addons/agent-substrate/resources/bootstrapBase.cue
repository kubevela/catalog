package main

bootstrapBase: {
	name: "substrate-bootstrap-base"
	type: "k8s-objects"
	dependsOn: [
		"namespaces",
	]
	properties: {
		objects: [
			{
				apiVersion: "v1"
				kind: "ServiceAccount"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "ate-system"
				}
			},
			{
				apiVersion: "v1"
				kind: "ServiceAccount"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "podcertificate-controller-system"
				}
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "Role"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "ate-system"
				}
				// get only the objects apply-pools.sh reads; create cannot be limited by name.
				rules: [
					{
						apiGroups: [""]
						resources: ["secrets"]
						resourceNames: ["actor-id-jwt-pool", "actor-id-ca-pool", "actor-id-ca-certs", "egress-mitm-ca-pool", "kagent-rustfs-credentials"]
						verbs: ["get"]
					},
					{
						apiGroups: [""]
						resources: ["configmaps"]
						resourceNames: ["ate-api-authentication"]
						verbs: ["get"]
					},
					{
						apiGroups: [""]
						resources: ["secrets", "configmaps"]
						verbs: ["create"]
					},
				]
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "RoleBinding"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "ate-system"
				}
				roleRef: {
					apiGroup: "rbac.authorization.k8s.io"
					kind: "Role"
					name: "substrate-bootstrap"
				}
				subjects: [
					{
						kind: "ServiceAccount"
						name: "substrate-bootstrap"
						namespace: "ate-system"
					},
				]
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "Role"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "podcertificate-controller-system"
				}
				rules: [
					{
						apiGroups: [""]
						resources: ["secrets"]
						resourceNames: ["service-dns-ca-pool", "pod-identity-ca-pool", "postgres-ca-pool"]
						verbs: ["get"]
					},
					{
						apiGroups: [""]
						resources: ["secrets"]
						verbs: ["create"]
					},
				]
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "RoleBinding"
				metadata: {
					name: "substrate-bootstrap"
					namespace: "podcertificate-controller-system"
				}
				roleRef: {
					apiGroup: "rbac.authorization.k8s.io"
					kind: "Role"
					name: "substrate-bootstrap"
				}
				subjects: [
					{
						kind: "ServiceAccount"
						name: "substrate-bootstrap"
						namespace: "ate-system"
					},
				]
			},
			// The Helm values Secret with the object store keys goes in the Application's
			// namespace. create cannot be limited by name; get and patch are.
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "Role"
				metadata: {
					name: "substrate-bootstrap-values"
					namespace: "vela-system"
				}
				rules: [
					{
						apiGroups: [""]
						resources: ["secrets"]
						resourceNames: ["substrate-rustfs-values"]
						verbs: ["get", "patch"]
					},
					{
						apiGroups: [""]
						resources: ["secrets"]
						verbs: ["create"]
					},
				]
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind: "RoleBinding"
				metadata: {
					name: "substrate-bootstrap-values"
					namespace: "vela-system"
				}
				roleRef: {
					apiGroup: "rbac.authorization.k8s.io"
					kind: "Role"
					name: "substrate-bootstrap-values"
				}
				subjects: [
					{
						kind: "ServiceAccount"
						name: "substrate-bootstrap"
						namespace: "ate-system"
					},
				]
			},
			{
				apiVersion: "v1"
				data: {
					"apply-pools.sh": #"""
						#!/bin/sh
						# Creates the Secrets and ConfigMap Substrate needs, only when missing, so reruns
						# and upgrades keep the existing keys. Reads what gen-pools.sh wrote to $OUT.
						set -eu
						OUT="${OUT:-/out}"
						ATE=ate-system
						PODCERT=podcertificate-controller-system
						VALUES_NS=vela-system

						# ensure <namespace> <name> <type> <key>...   (each key is a file in $OUT/<name>)
						ensure() {
						    ns="$1"; name="$2"; type="$3"; shift 3
						    if kubectl get secret -n "$ns" "$name" >/dev/null 2>&1; then
						        echo "secret $ns/$name exists, keeping it"
						        return
						    fi
						    args=""
						    for key in "$@"; do args="$args --from-file=$key=$OUT/$name/$key"; done
						    case "$type" in
						        tls) kubectl create secret tls "$name" -n "$ns" --cert="$OUT/$name/tls.crt" --key="$OUT/$name/tls.key" --dry-run=client -o json \
						                 | jq --rawfile pool "$OUT/$name/pool" '.data.pool = ($pool | @base64)' | kubectl create -f - ;;
						        *) # shellcheck disable=SC2086
						           kubectl create secret generic "$name" -n "$ns" $args ;;
						    esac
						}

						ensure "$ATE" actor-id-jwt-pool generic pool jwks
						ensure "$ATE" actor-id-ca-pool tls
						# The root must be the live pool's, not this run's: a retry after a
						# partial bootstrap keeps the pool created by the earlier attempt. kubectl
						# writes to a file in a command of its own, so set -e stops on its failure
						# (in a pipeline only jq's status counts), and ensure would keep an empty
						# ca.crt for good.
						kubectl get secret -n "$ATE" actor-id-ca-pool -o json > "$OUT/actor-id-ca-pool.json"
						jq -er '.data["tls.crt"] | @base64d' "$OUT/actor-id-ca-pool.json" > "$OUT/actor-id-ca-certs/ca.crt"
						# The copy holds the CA private key too: drop it once ca.crt is out.
						rm -f "$OUT/actor-id-ca-pool.json"
						grep -q 'BEGIN CERTIFICATE' "$OUT/actor-id-ca-certs/ca.crt" || { echo "actor-id-ca-pool has no tls.crt" >&2; exit 1; }
						ensure "$ATE" actor-id-ca-certs generic ca.crt
						ensure "$ATE" egress-mitm-ca-pool tls
						ensure "$PODCERT" service-dns-ca-pool tls
						ensure "$PODCERT" pod-identity-ca-pool tls
						ensure "$PODCERT" postgres-ca-pool tls

						# Object store keys, random per install. The atelet chart reads this Secret.
						ensure "$ATE" kagent-rustfs-credentials generic AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY

						# The substrate chart takes the same keys as Helm values (rustfs.accessKey and
						# rustfs.secretKey), so copy them from the live Secret into a values Secret
						# the substrate component reads through valuesFrom. It lives in the
						# Application's namespace: KubeVela reads valuesFrom sources only from there.
						# An install that already has kagent-rustfs-credentials keeps its keys. The
						# copy is always rewritten from the live Secret: it outlives the ate-system
						# namespace, so after a disable and enable it would hold the old keys.
						# kubectl in a command of its own, as above, so a failed read stops here instead
						# of overwriting the values Secret with nothing. A missing or empty key is an
						# error too: @base64d on null would yield junk, not fail.
						umask 077
						kubectl get secret -n "$ATE" kagent-rustfs-credentials -o json > "$OUT/rustfs-credentials.json"
						jq -e 'def key(k): .data[k] | if type == "string" and . != "" then @base64d else error("kagent-rustfs-credentials has no \(k)") end;
						    {rustfs: {accessKey: key("AWS_ACCESS_KEY_ID"), secretKey: key("AWS_SECRET_ACCESS_KEY")}}' \
						    "$OUT/rustfs-credentials.json" > "$OUT/rustfs-values.yaml"
						rm -f "$OUT/rustfs-credentials.json"
						kubectl create secret generic substrate-rustfs-values -n "$VALUES_NS" --from-file=values.yaml="$OUT/rustfs-values.yaml" \
						    --dry-run=client -o json | kubectl apply -f -
						rm -f "$OUT/rustfs-values.yaml"

						# ate-api-authentication: trust the cluster's service account issuer.
						if ! kubectl get configmap -n "$ATE" ate-api-authentication >/dev/null 2>&1; then
						    issuer="$(kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)"
						    auth="jwtProviders:
						- name: kubernetes
						  issuer: $issuer
						  audiences: [api.$ATE.svc]"
						    case "$issuer" in
						        https://kubernetes.default.svc|https://kubernetes.default.svc.cluster.local)
						            auth="$auth
						  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
						  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token" ;;
						    esac
						    kubectl create configmap ate-api-authentication -n "$ATE" --from-literal=authentication.yaml="$auth"
						fi
						echo "bootstrap complete"
						"""#
					"gen-pools.sh": #"""
						#!/bin/sh
						# Generates Substrate's CA pools and JWT pool into $OUT, one directory per
						# secret, in the format kagent's installer writes (pkg/install/substrate_init.go):
						#   CA pool: pool (JSON), tls.crt, tls.key        JWT pool: pool, jwks
						# Runs in an openssl container. apply-pools.sh creates only the missing Secrets.
						set -eu
						OUT="${OUT:-/out}"
						b64() { base64 -w0 "$1"; }
						b64url() { base64 -w0 "$1" | tr '+/' '-_' | tr -d '='; }

						# ca_pool <dir> <ed25519|p256>
						ca_pool() {
						    dir="$OUT/$1"; mkdir -p "$dir"
						    case "$2" in
						        ed25519) openssl genpkey -algorithm ED25519 -out "$dir/tls.key" ;;
						        p256) openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$dir/tls.key" ;;
						    esac
						    openssl req -x509 -new -key "$dir/tls.key" -days 365 -subj "/CN=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')" \
						        -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,digitalSignature,keyCertSign" \
						        -out "$dir/tls.crt"
						    openssl x509 -in "$dir/tls.crt" -outform DER -out "$dir/cert.der"
						    openssl pkcs8 -topk8 -nocrypt -in "$dir/tls.key" -outform DER -out "$dir/key.der"
						    printf '{"CAs":[{"ID":"1","SigningKeyPKCS8":"%s","RootCertificateDER":"%s"}],"ActiveForSigning":"1"}' \
						        "$(b64 "$dir/key.der")" "$(b64 "$dir/cert.der")" > "$dir/pool"
						    rm -f "$dir/cert.der" "$dir/key.der"
						}

						ca_pool actor-id-ca-pool ed25519
						ca_pool egress-mitm-ca-pool p256
						ca_pool service-dns-ca-pool ed25519
						ca_pool pod-identity-ca-pool ed25519
						ca_pool postgres-ca-pool ed25519

						# actor-id-ca-certs: the actor identity CA root, PEM.
						mkdir -p "$OUT/actor-id-ca-certs"
						cp "$OUT/actor-id-ca-pool/tls.crt" "$OUT/actor-id-ca-certs/ca.crt"

						# actor-id-jwt-pool: one ES256 authority, plus its public JWKS.
						dir="$OUT/actor-id-jwt-pool"; mkdir -p "$dir"
						openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$dir/key.pem"
						openssl pkcs8 -topk8 -nocrypt -in "$dir/key.pem" -outform DER -out "$dir/key.der"
						printf '{"Authorities":[{"ID":"1","Algorithm":"ES256","SigningKeyPKCS8":"%s"}],"ActiveForSigning":"1"}' \
						    "$(b64 "$dir/key.der")" > "$dir/pool"
						# Public point: the last 64 bytes of the SPKI DER are x||y.
						openssl pkey -in "$dir/key.pem" -pubout -outform DER | tail -c 64 > "$dir/xy.bin"
						head -c 32 "$dir/xy.bin" > "$dir/x.bin"; tail -c 32 "$dir/xy.bin" > "$dir/y.bin"
						printf '{"keys":[{"kty":"EC","crv":"P-256","x":"%s","y":"%s","kid":"1","alg":"ES256","use":"sig"}]}' \
						    "$(b64url "$dir/x.bin")" "$(b64url "$dir/y.bin")" > "$dir/jwks"
						rm -f "$dir/key.pem" "$dir/key.der" "$dir/xy.bin" "$dir/x.bin" "$dir/y.bin"

						# kagent-rustfs-credentials: random object store keys, hex so they need no quoting.
						dir="$OUT/kagent-rustfs-credentials"; mkdir -p "$dir"
						openssl rand -hex 16 | tr -d '\n' > "$dir/AWS_ACCESS_KEY_ID"
						openssl rand -hex 32 | tr -d '\n' > "$dir/AWS_SECRET_ACCESS_KEY"
						echo "generated: $(ls "$OUT" | tr '\n' ' ')"
						"""#
				}
				kind: "ConfigMap"
				metadata: {
					name: "substrate-bootstrap-scripts"
					namespace: "ate-system"
				}
			},
		]
	}
}
