A hook is identified by its `url`. The step lists the repository's hooks and, when none sends to that URL, adds one.
When one does and it matches what the step asks for (type, events in any order, content type, active, and branch filter
when set), it is left as it is. When it differs, the step fails, naming what differs, and changes nothing: the step
never edits or deletes a hook. Change it in Gitea, or delete it there and let the step add it again. A hook's secret
can't be read back from Gitea, so a changed secret alone is not noticed.

The secret, when `secretRef` names one, is read from that Secret in the Application's namespace and sent only to
Gitea, which signs each payload with it. It never appears in the step's outputs or errors.

Gitea refuses to send hooks to private addresses by default, which every receiver inside the cluster has: enable the
addon with `webhookAllowedHosts` holding `private` first, or the hook is made but every delivery fails.

## Example

Sends each push to `kargo/kargo-demo` to a Kargo webhook receiver in the cluster, signed with the secret in the
`kargo-demo-webhook` Secret's `secret` key.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: kargo-demo-git
  namespace: kargo-demo
spec:
  components: []
  workflow:
    steps:
      - name: notify-kargo
        type: gitea/v1alpha1/webhook
        properties:
          access: gitea
          repo: kargo/kargo-demo
          url: http://kargo-external-webhooks-server.kargo.svc/webhook/gitea/0123abcd
          secretRef:
            name: kargo-demo-webhook
```
