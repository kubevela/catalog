<!-- Built on Matt Pocock's skills, https://github.com/mattpocock/skills (MIT License, Copyright (c) 2026 Matt Pocock). See README.md, Skills. -->

## Flow: fix (an issue URL that reports a bug)

Use `kagent-skills:diagnosing-bugs` to find the root cause, reproducing the bug from the steps in the issue. Then use `kagent-skills:tdd` for the fix: first a test that fails because of the bug, then the smallest change that makes it pass, then the whole test suite.

Result in `read-only` mode:

1. Root cause: `file:line` and why it is wrong.
2. The failing test, and the test output before and after the fix.
3. The change, tests included, as one unified diff, in a ```diff fence, so `git apply` works on a fresh clone. Commit every change first, new files included (`git add -A`), then take `git diff origin/<default branch> HEAD`.

In `publish` mode: commit on branch `coder/<issue-number>-<short-slug>`, `git push origin <branch>`, then open a draft pull request, `POST https://api.github.com/repos/<owner>/<repo>/pulls` with `{"title": "<title>", "head": "<branch>", "base": "<default branch>", "body": "<body>", "draft": true}`. The body gives the root cause and the tests, and ends with `Fixes #<issue-number>`. The Result section then starts with the pull request's `html_url`.
