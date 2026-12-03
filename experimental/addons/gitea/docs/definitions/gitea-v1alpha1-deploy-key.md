A deploy key gives git over SSH access to one repository. Gitea takes one with SSH off, but it is of use only with
the addon's `ssh` on. A key is identified by its `title`. The step lists the repository's deploy keys and, when none
has that title, adds the key. When one does and it holds the same key (its comment aside) with the same access, it is left as it is;
when it holds another key or access, the step fails and changes nothing. Gitea can't edit a key, and the step never
deletes one: delete it in Gitea and let the step add it again, or give the new key another title.

Only a public key in OpenSSH form is sent. `publicKeyRef` reads it from a Secret in the Application's namespace, such
as the one `flux create secret git` writes, whose `identity.pub` is the default key; the step reads the Secret but sends
only that key. Anything that isn't an OpenSSH public key, a private key above all, fails the step without being shown.

## Example

Lets Flux read `kargo/kargo-demo` over SSH with the key pair in the `flux-kargo-demo` Secret, made by
`flux create secret git flux-kargo-demo --url=ssh://git@gitea-ssh.gitea.svc.cluster.local/kargo/kargo-demo.git`.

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
      - name: flux-read-key
        type: gitea/v1alpha1/deploy-key
        properties:
          access: gitea
          repo: kargo/kargo-demo
          title: flux
          publicKeyRef:
            name: flux-kargo-demo
```
