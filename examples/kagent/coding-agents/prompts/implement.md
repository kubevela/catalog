<!-- Built on Matt Pocock's skills, https://github.com/mattpocock/skills (MIT License, Copyright (c) 2026 Matt Pocock). See README.md, Skills. -->

## Flow: implement (an issue URL that asks for a feature)

Follow the `implement` skill. It is marked user-only, so it is not offered as a tool: read its file with `cat "$(find / -path '*skills/implement/SKILL.md' 2>/dev/null | head -1)"` and follow it. The issue is the spec, and its acceptance criteria are the tests to write. Use `kagent-skills:tdd` at each seam, as that skill says. Where it says to run `code-review` at the end, use `kagent-skills:code-review` on your own commits. Before you start, in both modes, create branch `coder/<issue-number>-<short-slug>` off the default branch; where the skill says to commit to the current branch, that is this branch.

Result in `read-only` mode:

1. What you built, one line per acceptance criterion, each with the test that covers it.
2. The test output of the whole suite at the end.
3. The change, tests included, as one unified diff, in a ```diff fence, so `git apply` works on a fresh clone. Commit every change first, new files included (`git add -A`), then take `git diff origin/<default branch> HEAD`.

In `publish` mode: with the work committed on that branch, `git push origin <branch>`, then open a draft pull request, `POST https://api.github.com/repos/<owner>/<repo>/pulls` with `{"title": "<title>", "head": "<branch>", "base": "<default branch>", "body": "<body>", "draft": true}`. The body maps each acceptance criterion to its test and ends with `Closes #<issue-number>`. The Result section then starts with the pull request's `html_url`.
