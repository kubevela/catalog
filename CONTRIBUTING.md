# Contributing to KubeVela Catalog

Thanks for your interest in KubeVela Catalog, part of the KubeVela project.
Contributions of every kind are welcome. This page covers what you need before
your first pull request, and links to the
[KubeVela contributor guide](https://kubevela.io/docs/contributor/overview)
for everything else.

## Code of Conduct

Please read [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md) before taking part.

## Finding something to work on

Pick up a [good first issue](https://github.com/kubevela/catalog/labels/good%20first%20issue)
or a [help wanted](https://github.com/kubevela/catalog/labels/help%20wanted) issue, or
[open a new issue](https://github.com/kubevela/catalog/issues/new) if none exists.
Before starting work, comment on the issue and ask a maintainer to assign it
to you. [Issues before pull requests](https://github.com/kubevela/community/blob/main/GOVERNANCE.md#issues-before-pull-requests)
explains why and lists the exemptions.

## Quick start

You need Go (the version in `go.mod`), `make` and, to try an addon, the `vela` CLI and a cluster.

```bash
make check-addon-markers  # addon metadata markers (CI runs this)
make check-addon-semver   # an addon change must bump its version (CI runs this)
go test ./...             # Go tests for the tooling (CI runs this)
```

## Contributing an addon

See [Create an addon](./README.md#create-an-addon) and [Contribute an addon](./README.md#contribute-an-addon) in the README. For a pull request that changes an addon, prefix the title with `[Addon]`, as in `[Addon] Fix: correct the fluxcd chart version`.

## Pull request titles and commit messages

Use `<Type>[optional scope]: <subject>`, with the type capitalized, for example
`Fix: handle a missing kubeconfig` or `Feat(cli): add a --dry-run flag`. The
accepted types are listed in [Commit message format](https://kubevela.io/docs/contributor/code-contribute#commit-message-format).

## Sign your commits (DCO)

Every commit must carry a `Signed-off-by` line certifying that you wrote the
code and can contribute it under the project license. Add it with `-s`:

```bash
git commit -s -m "Fix: your change"
```

The DCO check blocks the pull request without it. See
[Sign Your Commits (DCO)](https://kubevela.io/docs/contributor/code-contribute#sign-your-commits-dco)
for how to fix commits you already pushed.

## More

- **Governance**: [GOVERNANCE.md](./GOVERNANCE.md)
- **Security**: do not open a public issue for a vulnerability. Follow [SECURITY.md](./SECURITY.md).
- **Community**: Slack, meetings and how to get involved are in [COMMUNITY.md](./COMMUNITY.md).
