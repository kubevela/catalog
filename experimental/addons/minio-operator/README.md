# minio-operator

MinIO is a Kubernetes-native high performance object store with an S3-compatible API. The MinIO Kubernetes Operator supports deploying MinIO Tenants onto private and public cloud infrastructures ("Hybrid" Cloud).

> **This addon is deprecated, and won't be replaced.** MinIO archived both `minio/minio` and `minio/operator` in
> 2026. The last community release is RELEASE.2025-10-15, and the 2026 CVEs are fixed only in MinIO's commercial
> AIStor. The `minio/minio` server image is gone from Docker Hub too, so a Tenant pod that restarts on another node
> can't pull its image.
>
> **Copy your data out now, while your Tenants still run.** `rclone copy` (or `mc mirror`) from each bucket to the
> new store does the job, then point your clients at the new endpoint and keys. Don't restart or reschedule a Tenant
> before that unless you've mirrored its image somewhere you control.
>
> Where to go (both addons are on their way to the experimental registry):
>
> - **SeaweedFS** (the `seaweedfs` addon): a light S3-compatible store, the closest swap for most MinIO setups.
> - **Rook Ceph** (the `rook-ceph` addon): object storage through the Ceph Object Gateway, for when you want block
>   and file storage from the same cluster too.
>
> The addon keeps working as it is, so nothing you run today moves under you.

## Install

Add experimental registry
```shell
$ vela addon registry add experimental --type=helm --endpoint=https://addons.kubevela.net/experimental/
```

Enable this addon
```shell
$ vela addon enable minio-operator
```

```shell
$ vela ls -A | grep minio
default         tenant-sample           minio-tenant                            minio-tenant                                    rendering       healthy
vela-system     addon-minio-operator    ns-minio-operator                       k8s-objects                                     running         healthy
vela-system     └─                      minio-operator                          helm                                            running         healthy Fetch repository successfully, Create helm release
```

Disable this addon
```shell
$ vela addon disable minio-operator
```

> **Disabling deletes every Tenant, and can take its data with it.** The operator's chart installs the Tenant CRD with
> its release, so the disable uninstalls the CRD, and Kubernetes deletes every Tenant on the cluster. Copy your data
> out and delete your Tenants yourself first, or keep the addon enabled until you have.

## Use minio-operator

### Access the Operator Console to interact with tenant.

Run the following command to create a local proxy to the MinIO Operator Console:

```shell
# Get JWT Token to access the console
$ kubectl get secret -n minio-operator console-sa-secret -o=jsonpath='{.data.token}' | base64 --decode
# token will be shown here copy to enter in UI

# Port forward the console
$ kubectl port-forward -n minio-operator svc/console 9090:9090
```

Access the console on port 9090.

Each MinIO tenant represents an independent MinIO Object Store within the Kubernetes cluster

### Build the Tenant Configuration

The Operator Console **Create New Tenant** walkthrough builds out
a MinIO Tenant. The following list describes the basic configuration sections.

- **Name** - Specify the *Name*, *Namespace*, and *Storage Class* for the new Tenant.

  The *Storage Class* must correspond to a [Storage Class](#default-storage-class) that corresponds
  to [Local Persistent Volumes](#local-persistent-volumes) that can support the MinIO Tenant.

  The *Namespace* must correspond to an existing [Namespace](#minio-tenant-namespace) that does *not* contain any other
  MinIO Tenant.

  Enable *Advanced Mode* to access additional advanced configuration options.

- **Tenant Size** - Specify the *Number of Servers*, *Number of Drives per Server*, and *Total Size* of the Tenant.

  The *Resource Allocation* section summarizes the Tenant configuration
  based on the inputs above.

  Additional configuration inputs may be visible if *Advanced Mode* was enabled
  in the previous step.

- **Preview Configuration** - summarizes the details of the new Tenant.

After configuring the Tenant to your requirements, click **Create** to create the new tenant.

The Operator Console displays credentials for connecting to the MinIO Tenant. You *must* download and secure these
credentials at this stage. You cannot trivially retrieve these credentials later.

You can monitor Tenant creation from the Operator Console.

### Connect to the Tenant

Use the following command to list the services created by the MinIO
Operator:

```sh
$ kubectl get svc -n NAMESPACE
```

Replace `NAMESPACE` with the namespace for the MinIO Tenant. The output
resembles the following:

```sh
NAME                             TYPE            CLUSTER-IP        EXTERNAL-IP   PORT(S)      
minio                            LoadBalancer    10.104.10.9       <pending>     443:31834/TCP
myminio-console                  LoadBalancer    10.104.216.5      <pending>     9443:31425/TCP
myminio-hl                       ClusterIP       None              <none>        9000/TCP
myminio-log-hl-svc               ClusterIP       None              <none>        5432/TCP
myminio-log-search-api           ClusterIP       10.102.151.239    <none>        8080/TCP
myminio-prometheus-hl-svc        ClusterIP       None              <none>        9090/TCP
```

Applications *internal* to the Kubernetes cluster should use the `minio` service for performing object storage
operations on the Tenant.

Administrators of the Tenant should use the `minio-tenant-1-console` service to access the MinIO Console and manage the
Tenant, such as provisioning users, groups, and policies for the Tenant.

MinIO Tenants deploy with TLS enabled by default, where the MinIO Operator uses the
Kubernetes `certificates.k8s.io` API to generate the required x.509 certificates. Each
certificate is signed using the Kubernetes Certificate Authority (CA) configured during
cluster deployment. While Kubernetes mounts this CA on Pods in the cluster, Pods do
*not* trust that CA by default. You must copy the CA to a directory such that the
`update-ca-certificates` utility can find and add it to the system trust store to
enable validation of MinIO TLS certificates:

```sh
$ cp /var/run/secrets/kubernetes.io/serviceaccount/ca.crt /usr/local/share/ca-certificates/
update-ca-certificates
```

For applications *external* to the Kubernetes cluster, you must configure
[Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/) or a
[Load Balancer](https://kubernetes.io/docs/concepts/services-networking/service/#loadbalancer) to
expose the MinIO Tenant services. Alternatively, you can use the `kubectl port-forward` command
to temporarily forward traffic from the local host to the MinIO Tenant.

For more please visit https://min.io/docs/minio/kubernetes/upstream/operations/deploy-manage-tenants.html.
