## Example

The same task for every Project, which a Stage runs with `kind: ClusterPromotionTask`. A platform team keeps it in its own Application.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: kargo-tasks
  namespace: platform
spec:
  components:
    - name: kustomize-promote
      type: kargo/v1alpha1/cluster-promotion-task
      properties:
        vars:
          - name: repoURL
          - name: image
        steps:
          - uses: git-clone
            config:
              repoURL: ${{ vars.repoURL }}
              checkout:
                - branch: main
                  path: ./src
          - uses: kustomize-set-image
            as: update
            config:
              path: ./src/overlays/${{ ctx.stage }}
              images:
                - image: ${{ vars.image }}
                  tag: ${{ imageFrom(vars.image).Tag }}
          - uses: git-commit
            config:
              path: ./src
              message: ${{ outputs.update.commitMessage }}
          - uses: git-push
            config:
              path: ./src
```
