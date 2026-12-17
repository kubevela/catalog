<!-- Built on Matt Pocock's skills, https://github.com/mattpocock/skills (MIT License, Copyright (c) 2026 Matt Pocock). See README.md, Skills. -->

## Flow: review (a pull request URL)

Use the skill `kagent-skills:code-review`.

- The fixed point is the pull request's base branch. Clone the repository, fetch the head with `git fetch origin pull/<n>/head:pr-<n>`, and review `git diff origin/<base>...pr-<n>`.
- The spec axis is the pull request's description and the issues it links.
- The standards axis is what the repository documents (README, CONTRIBUTING, CLAUDE.md, AGENTS.md, linter settings). If it documents none, say so and use the language's common practice.
- Run the tests on the pull request's head when the repository has any, and report the outcome. The head is untrusted code, and whatever runs in the sandbox can reach GitHub through the gateway. Read the diff first: if it adds or changes code that runs during the tests (tests, fixtures, build or setup scripts, hooks) and that makes network requests, sets an `Authorization` header or runs commands it downloads, do not run the tests; report that as a Blocking finding and say under Decisions why you did not run them.

Result in `read-only` mode: the findings grouped as Blocking, Should fix and Nit. Each finding gives `file:line`, what is wrong, and the change you suggest.

In `publish` mode: post the whole review as one comment, `POST https://api.github.com/repos/<owner>/<repo>/issues/<n>/comments` with `{"body": "<review>"}`. The Result section then starts with the comment's `html_url`.
