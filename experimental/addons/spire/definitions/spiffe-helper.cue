import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strings"
)

"spiffe-helper": {
	type: "trait"
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/mtls.yaml"
	}
	labels: {}
	description: "Write the component's X.509 SVID, private key and trust bundle to files and keep them renewed, for software that reads certificates from disk rather than speaking the SPIFFE Workload API."
	attributes: {
		podDisruptive: true
		// Not Jobs: the helper sidecar never exits, so the pod would never complete.
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
	}
}
template: {
	targetContainers: [...string]
	if parameter.containers != _|_ {
		targetContainers: parameter.containers
	}
	if parameter.containers == _|_ {
		targetContainers: [context.output.spec.template.spec.containers[0].name]
	}

	configName: "\(context.name)-spiffe-helper"
	socketDir:  "/spiffe-workload-api"
	helperDir:  "/spiffe-certs"
	configDir:  "/etc/spiffe-helper"

	jwtLines: [
		if parameter.jwtBundleFileName != _|_ {
			"jwt_bundle_file_name = \"\(parameter.jwtBundleFileName)\""
		},
		// The helper writes both as 0600 unless told otherwise, which a
		// component running as another user could not read.
		if parameter.jwtBundleFileName != _|_ {
			"jwt_bundle_file_mode = \(parameter.certFileMode)"
		},
		if parameter.jwtSVIDs != _|_ {
			"jwt_svid_file_mode = \(parameter.keyFileMode)"
		},
		if parameter.jwtSVIDs != _|_ {
			"jwt_svids = [" + strings.Join([for j in parameter.jwtSVIDs {
				"{jwt_audience = \"\(j.audience)\", jwt_svid_file_name = \"\(j.fileName)\"}"
			}], ", ") + "]"
		},
	]

	helperConfig: strings.Join(list.Concat([[
		"agent_address = \"\(socketDir)/spire-agent.sock\"",
		"cmd = \"\"",
		"cert_dir = \"\(helperDir)\"",
		"svid_file_name = \"\(parameter.certFileName)\"",
		"svid_key_file_name = \"\(parameter.keyFileName)\"",
		"svid_bundle_file_name = \"\(parameter.bundleFileName)\"",
		"cert_file_mode = \(parameter.certFileMode)",
		"key_file_mode = \(parameter.keyFileMode)",
		"include_federated_domains = \(parameter.includeFederatedDomains)",
	], jwtLines]), "\n") + "\n"

	helperMounts: [
		{name: "spiffe-workload-api", mountPath: socketDir, readOnly: true},
		{name: "spiffe-helper-config", mountPath: configDir, readOnly: true},
		{name: "spiffe-certs", mountPath: helperDir},
	]
	// Everything the restricted Pod Security level asks of a container, so
	// that the trait works in a namespace held to it. The image's own user
	// is root, which that level refuses.
	helperSecurity: {
		allowPrivilegeEscalation: false
		readOnlyRootFilesystem:   true
		runAsNonRoot:             true
		runAsUser:                parameter.runAsUser
		runAsGroup:               parameter.runAsUser
		capabilities: drop: ["ALL"]
		seccompProfile: type: "RuntimeDefault"
	}

	// The helper reads its configuration when it starts, so a change to it
	// has to restart the pods: the hash changes with the configuration.
	patch: spec: template: metadata: annotations: "spiffe-helper/config-hash": hex.Encode(sha256.Sum256(helperConfig))
	patch: spec: template: spec: {
		// +patchKey=name
		volumes: [
			{
				name: "spiffe-workload-api"
				csi: {
					driver:   "csi.spiffe.io"
					readOnly: true
				}
			},
			{
				name: "spiffe-helper-config"
				configMap: name: configName
			},
			{
				name: "spiffe-certs"
				emptyDir: medium: "Memory"
			},
		]
		// Fetches the files once and exits, so that they exist before the
		// component's containers start.
		// +patchKey=name
		initContainers: [{
			name:  "spiffe-helper-init"
			image: parameter.image
			args: ["-config", "\(configDir)/helper.conf", "-daemon-mode=false"]
			volumeMounts:    helperMounts
			securityContext: helperSecurity
			if parameter.resources != _|_ {
				resources: parameter.resources
			}
		}]
		// +patchKey=name
		containers: [
			for t in targetContainers {
				name: t
				// +patchKey=name
				volumeMounts: [{
					name:      "spiffe-certs"
					mountPath: parameter.mountPath
					readOnly:  true
				}]
			},
			// Rewrites the files before the SVID expires.
			{
				name:  "spiffe-helper"
				image: parameter.image
				args: ["-config", "\(configDir)/helper.conf"]
				volumeMounts:    helperMounts
				securityContext: helperSecurity
				if parameter.resources != _|_ {
					resources: parameter.resources
				}
			},
		]
	}

	outputs: "spiffe-helper-config": {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: configName
		data: "helper.conf": helperConfig
	}

	parameter: {
		// +usage=Directory the files are mounted in, read-only, in the component's containers.
		mountPath: *"/var/run/secrets/spiffe" | string
		// +usage=Names of the containers that get the files. Each has to be a container of the component. Defaults to the component's first container.
		containers?: [...string]
		// +usage=File name of the X.509 SVID: the certificate and its intermediates, PEM.
		certFileName: *"tls.crt" | string
		// +usage=File name of the SVID's private key, PEM.
		keyFileName: *"tls.key" | string
		// +usage=File name of the trust bundle: the CA certificates that verify peers, PEM.
		bundleFileName: *"ca.crt" | string
		// +usage=Put the bundles of federated trust domains in the trust bundle file too. Pair it with federatesWith on the spiffe-id trait.
		includeFederatedDomains: *false | bool
		// +usage=JWT SVIDs to write as well, one file per audience.
		jwtSVIDs?: [...{
			// +usage=Audience the token is for.
			audience: string
			// +usage=File name of the token.
			fileName: string
		}]
		// +usage=File name to write the JWT bundle (JWKS) to. Not written by default.
		jwtBundleFileName?: string
		// +usage=Mode of the certificate, bundle and JWT bundle files, octal.
		certFileMode: *"0644" | string
		// +usage=Mode of the private key file and of JWT SVID files, octal. The default lets a container running as any user read it; the volume is in memory and only the containers named above mount it. Tighten it when the helper and the component run as the same user.
		keyFileMode: *"0644" | string
		// +usage=User and group the helper containers run as. Any user but root; the files it writes are readable by others through certFileMode and keyFileMode.
		runAsUser: *65532 | (int & >0)
		// +usage=The spiffe-helper image.
		image: *"ghcr.io/spiffe/spiffe-helper:0.12.4" | string
		// +usage=Resource requests and limits of the helper containers.
		resources?: {
			requests?: [string]: string
			limits?: [string]:   string
		}
	}
}
