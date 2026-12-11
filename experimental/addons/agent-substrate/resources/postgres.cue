package main

postgres: {
	name: "postgres"
	type: "k8s-objects"
	dependsOn: [
		"substrate-podcert",
	]
	properties: {
		objects: [
			{
				apiVersion: "v1"
				data: {
					"pg_hba.conf": #"""
						local all all trust
						hostssl all postgres all reject
						hostssl kagent kagent_owner_user,kagent_readwrite_user,substrate_owner_user,substrate_readwrite_user all cert
						"""#
					"postgresql.conf": #"""
						listen_addresses = '*'
						ssl = on
						ssl_cert_file = '/run/servicedns.podcert.ate.dev/credential-bundle.pem'
						ssl_key_file = '/run/servicedns.podcert.ate.dev/credential-bundle.pem'
						ssl_ca_file = '/run/postgres.podcert.ate.dev/trust-bundle.pem'
						hba_file = '/etc/postgresql/pg_hba.conf'
						"""#
					"reload-tls.sh": #"""
						set -eu
						trap 'exit 0' TERM INT

						CERT=/run/servicedns.podcert.ate.dev/credential-bundle.pem
						CA=/run/postgres.podcert.ate.dev/trust-bundle.pem
						reloaded=""
						while true; do
						  # The pod certificate and trust bundle can mount after this container starts.
						  if ! current="$(sha256sum "$CERT" "$CA" /etc/postgresql/pg_hba.conf 2>/dev/null)"; then
						    sleep 5 &
						    wait $!
						    continue
						  fi
						  if [ "$current" != "$reloaded" ] \
						    && psql -U "$POSTGRES_USER" -d postgres -Atc 'SELECT pg_reload_conf()' >/dev/null 2>&1; then
						    reloaded="$current"
						  fi
						  sleep 60 &
						  wait $!
						done
						"""#
				}
				kind: "ConfigMap"
				metadata: {
					name: "kagent-postgresql"
					namespace: "ate-system"
				}
			},
			{
				apiVersion: "v1"
				kind: "PersistentVolumeClaim"
				metadata: {
					name: "kagent-postgresql"
					namespace: "ate-system"
				}
				spec: {
					accessModes: [
						"ReadWriteOnce",
					]
					resources: {
						requests: {
							storage: "500Mi"
						}
					}
				}
			},
			{
				apiVersion: "apps/v1"
				// A StatefulSet so the pod name is fixed (kagent-postgresql-0) and the
				// setup Jobs' pods/exec permission can name it.
				kind: "StatefulSet"
				metadata: {
					labels: {
						"app.kubernetes.io/component": "database"
						"app.kubernetes.io/instance": "kagent"
						"app.kubernetes.io/managed-by": "kagent-cli"
						"app.kubernetes.io/name": "kagent"
					}
					name: "kagent-postgresql"
					namespace: "ate-system"
				}
				spec: {
					replicas: 1
					selector: {
						matchLabels: {
							"app.kubernetes.io/component": "database"
							"app.kubernetes.io/instance": "kagent"
							"app.kubernetes.io/managed-by": "kagent-cli"
							"app.kubernetes.io/name": "kagent"
						}
					}
					serviceName: "kagent-postgresql"
					template: {
						metadata: {
							labels: {
								"app.kubernetes.io/component": "database"
								"app.kubernetes.io/instance": "kagent"
								"app.kubernetes.io/managed-by": "kagent-cli"
								"app.kubernetes.io/name": "kagent"
							}
						}
						spec: {
							containers: [
								{
									args: [
										"-c",
										"config_file=/etc/postgresql/postgresql.conf",
									]
									env: [
										{
											name: "POSTGRES_DB"
											value: "kagent"
										},
										{
											name: "POSTGRES_USER"
											value: "postgres"
										},
										{
											name: "POSTGRES_HOST_AUTH_METHOD"
											value: "trust"
										},
										{
											name: "PGDATA"
											value: "/var/lib/postgresql/data/pgdata"
										},
									]
									image: "postgres:18-alpine@sha256:9a8afca54e7861fd90fab5fdf4c42477a6b1cb7d293595148e674e0a3181de15"
									imagePullPolicy: "IfNotPresent"
									livenessProbe: {
										exec: {
											command: [
												"sh",
												"-c",
												"pg_isready -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\"",
											]
										}
										initialDelaySeconds: 20
										periodSeconds: 10
									}
									name: "postgresql"
									ports: [
										{
											containerPort: 5432
											name: "postgresql"
										},
									]
									readinessProbe: {
										exec: {
											command: [
												"sh",
												"-c",
												"pg_isready -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\"",
											]
										}
										initialDelaySeconds: 5
										periodSeconds: 5
									}
									resources: {
										limits: {
											cpu: "500m"
											memory: "512Mi"
										}
										requests: {
											cpu: "250m"
											memory: "256Mi"
										}
									}
									volumeMounts: [
										{
											mountPath: "/var/lib/postgresql/data"
											name: "data"
										},
										{
											mountPath: "/etc/postgresql"
											name: "config"
										},
										{
											mountPath: "/run/servicedns.podcert.ate.dev"
											name: "servicedns"
											readOnly: true
										},
										{
											mountPath: "/run/postgres.podcert.ate.dev"
											name: "postgres-ca"
											readOnly: true
										},
										{
											mountPath: "/var/run/postgresql"
											name: "socket"
										},
									]
								},
							]
							initContainers: [
								{
									command: [
										"/bin/sh",
										"/etc/postgresql/reload-tls.sh",
									]
									env: [
										{
											name: "POSTGRES_USER"
											value: "postgres"
										},
									]
									image: "postgres:18-alpine@sha256:9a8afca54e7861fd90fab5fdf4c42477a6b1cb7d293595148e674e0a3181de15"
									name: "tls-reloader"
									resources: {
										requests: {
											cpu: "10m"
											memory: "32Mi"
										}
									}
									restartPolicy: "Always"
									securityContext: {
										runAsUser: 70
									}
									volumeMounts: [
										{
											mountPath: "/etc/postgresql"
											name: "config"
										},
										{
											mountPath: "/run/servicedns.podcert.ate.dev"
											name: "servicedns"
											readOnly: true
										},
										{
											mountPath: "/run/postgres.podcert.ate.dev"
											name: "postgres-ca"
											readOnly: true
										},
										{
											mountPath: "/var/run/postgresql"
											name: "socket"
										},
									]
								},
							]
							securityContext: {
								fsGroup: 70
								fsGroupChangePolicy: "OnRootMismatch"
								seccompProfile: {
									type: "RuntimeDefault"
								}
							}
							volumes: [
								{
									name: "data"
									persistentVolumeClaim: {
										claimName: "kagent-postgresql"
									}
								},
								{
									configMap: {
										name: "kagent-postgresql"
									}
									name: "config"
								},
								{
									name: "servicedns"
									projected: {
										defaultMode: 384
										sources: [
											{
												podCertificate: {
													credentialBundlePath: "credential-bundle.pem"
													keyType: "ECDSAP256"
													signerName: "servicedns.podcert.ate.dev/identity"
												}
											},
										]
									}
								},
								{
									name: "postgres-ca"
									projected: {
										sources: [
											{
												clusterTrustBundle: {
													labelSelector: {
														matchLabels: {
															"podcert.ate.dev/canarying": "live"
														}
													}
													path: "trust-bundle.pem"
													signerName: "postgres.podcert.ate.dev/identity"
												}
											},
										]
									}
								},
								{
									emptyDir: {}
									name: "socket"
								},
							]
						}
					}
				}
			},
			{
				apiVersion: "v1"
				kind: "Service"
				metadata: {
					name: "kagent-postgresql"
					namespace: "ate-system"
				}
				spec: {
					ports: [
						{
							name: "postgresql"
							port: 5432
							targetPort: "postgresql"
						},
					]
					selector: {
						"app.kubernetes.io/component": "database"
						"app.kubernetes.io/instance": "kagent"
						"app.kubernetes.io/managed-by": "kagent-cli"
						"app.kubernetes.io/name": "kagent"
					}
				}
			},
			{
				apiVersion: "v1"
				kind: "Secret"
				metadata: {
					name: "substrate-postgres-readwrite"
					namespace: "ate-system"
				}
				stringData: {
					readWriteConnectionString: "postgresql://substrate_readwrite_user@kagent-postgresql.ate-system.svc:5432/kagent?sslmode=verify-full&sslrootcert=/run/servicedns.podcert.ate.dev/trust-bundle.pem&sslcert=/run/postgres.podcert.ate.dev/substrate_readwrite_user.pem&sslkey=/run/postgres.podcert.ate.dev/substrate_readwrite_user.pem"
				}
				type: "Opaque"
			},
			{
				apiVersion: "v1"
				kind: "Secret"
				metadata: {
					name: "substrate-postgres-owner"
					namespace: "ate-system"
				}
				stringData: {
					ownerConnectionString: "postgresql://substrate_owner_user@kagent-postgresql.ate-system.svc:5432/kagent?sslmode=verify-full&sslrootcert=/run/servicedns.podcert.ate.dev/trust-bundle.pem&sslcert=/run/postgres.podcert.ate.dev/substrate_owner_user.pem&sslkey=/run/postgres.podcert.ate.dev/substrate_owner_user.pem"
				}
				type: "Opaque"
			},
		]
	}
}
