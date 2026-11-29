### GitHub & kubevela automation

The bot is configured via [issue-commands.json](https://github.com/kubevela/catalog/blob/master/.github/issue-commands.json)
and the [issue-commands workflow](https://github.com/kubevela/catalog/blob/master/.github/workflows/issue-commands.yml). It works the same way as in
[kubevela/kubevela](https://github.com/kubevela/kubevela/blob/master/.github/bot.md).
By default, users with write access to the repo can use the comment commands.
The [userlist](https://github.com/kubevela/catalog/blob/master/.github/comment.userlist) file adds members who do not have write access and help with issue triage.
Keep it the same as the [kubevela/kubevela userlist](https://github.com/kubevela/kubevela/blob/master/.github/comment.userlist).

Comment commands:
* Write `/needsInvestigation` in a comment, and the bot adds the `needs-investigation` label.
* Write `/needsMoreInfo` in a comment, and the bot adds the `needs-info` label.
* Write `/duplicate #<number>` to add the `duplicate` label. Give the number of the other issue.
* Write `/type/*` in a comment, and the bot adds that label: `type/bug`, `type/chore`, `type/ci`, `type/docs`, `type/feature`, `type/question`.
* Write `/area/*` in a comment, and the bot adds that label: `area/ci`, `area/cloudshell`, `area/crossplane`, `area/dex`, `area/flink`, `area/fluxcd`, `area/keda`, `area/minio-operator`, `area/model-serving`, `area/new-addon`, `area/observability`, `area/ocm`, `area/registry`, `area/terraform`, `area/tooling`, `area/velaux`, `area/workflow`.
* Write `/priority/*` in a comment, and the bot adds that label.

Read about the label categories in [ISSUE_TRIAGE.md](https://github.com/kubevela/community/blob/main/ISSUE_TRIAGE.md).

Label commands:

* Add the label `bot/duplicate`, and the bot adds the `duplicate` label and closes the issue with a standard message.
* Add the label `bot/no new info` to close an issue where we asked for more info and got no update in at least 14 days.
* Add the label `bot/close feature request` to close a feature request with a standard message.

Assign:
A maintainer or a listed triager must assign an issue to you before you open a pull request (see [CONTRIBUTING.md](https://github.com/kubevela/kubevela/blob/master/CONTRIBUTING.md)).
* Maintainers (users with write access) and triagers listed in the [userlist](https://github.com/kubevela/catalog/blob/master/.github/comment.userlist) write `/assign githubname` in a comment, and the bot assigns the issue to that person. A bare `/assign` assigns it to the person who wrote the comment, and `/assign -githubname` removes that assignee.
* If anyone else writes `/assign`, the bot does not assign the issue. It replies once with the assignment rule and asks the contributor to wait for a maintainer to assign it.
* To ask for an issue, comment on it and say how you plan to fix it, then wait for a maintainer or a listed triager to assign it to you.
