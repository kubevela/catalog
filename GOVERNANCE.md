# Governance

KubeVela Catalog is governed as part of the KubeVela project. This is a short map.
The full governance document, which covers every repository in the KubeVela
organizations and how the document itself can be amended, lives in
[kubevela/community/GOVERNANCE.md](https://github.com/kubevela/community/blob/main/GOVERNANCE.md).

## Code of Conduct

KubeVela Catalog follows the CNCF Code of Conduct. See [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md).

## Meetings

The monthly KubeVela community call is open to the public and is the main
place to discuss pull requests across the project. See
[community meetings](https://github.com/kubevela/community#community-meetings)
for the schedule and joining links.

## Proposals and issues

Changes that introduce new behavior or change existing requirements go through
a KubeVela Enhancement Proposal, tracked under
[kubevela/kubevela design/](https://github.com/kubevela/kubevela/tree/master/design).

Every change needs an issue assigned by a maintainer before a pull request is
raised. The rule and its exemptions are set for all KubeVela repositories in
[Issues before pull requests](https://github.com/kubevela/community/blob/main/GOVERNANCE.md#issues-before-pull-requests).
See [CONTRIBUTING.md](./CONTRIBUTING.md).

## Membership

KubeVela has three levels of membership beyond contributor: Reviewer, Approver
and Maintainer. See
[community membership](https://github.com/kubevela/community/blob/main/community-membership.md)
for what each level requires, and
[OWNERS.md](https://github.com/kubevela/community/blob/main/OWNERS.md) for who
holds each role. Code review in this repository is routed by
[CODEOWNERS](./.github/CODEOWNERS).

## Security

Security vulnerabilities are handled privately per [SECURITY.md](./SECURITY.md),
never as a public issue.

## Releases

Only maintainers can cut a release. Each addon is versioned on its own: a merged change that bumps an addon's version is tagged and published by the addon workflows.
