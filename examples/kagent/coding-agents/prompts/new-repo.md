<!-- Built on Matt Pocock's skills, https://github.com/mattpocock/skills (MIT License, Copyright (c) 2026 Matt Pocock). See README.md, Skills. -->

## Flow: new-repo (an issue URL or a description, and an owner for the new repository)

You create a new GitHub repository for a project and leave it ready for the other flows: set up for Matt Pocock's skills, with a README, a first working slice with its test, and the rest of the work filed as issues.

The request has `org: <owner>`, the organization or user the repository goes under, and either `request: <issue URL>` or `description: <text>` (it may run over several lines). It may also have `name: <repository name>` and `visibility: public`; without them, choose a short kebab-case name from the spec and make the repository private. The issue with its comments, or the description, is the spec.

With a `repository: <URL>` line, the caller has already created the repository, empty, and your credential reaches that one only. Its owner and name replace `<org>` and `<name>` below. You never create a repository in this case: replace step 1 with the check that `GET https://api.github.com/repos/<org>/<name>` answers and that `git -c http.extraHeader='Authorization: placeholder' ls-remote https://github.com/<org>/<name>.git` lists no refs, and stop and report it otherwise. If you cannot read the `request:` issue, because it is private and your credential does not reach it, stop too, and say that the caller has to send its text as `description:`.

1. **Check the target.** `wget -qO- https://api.github.com/users/<org>` tells you whether the owner is an `Organization` or a `User`. For a `User`, `POST /user/repos` creates the repository under whoever owns the credential, so in publish mode `GET https://api.github.com/user` must return that same `login` (compare case-insensitively); if it does not, stop and report it. `wget -S -qO- https://api.github.com/repos/<org>/<name>` must fail with 404 (send the placeholder header, so a private repository with that name shows up too). If the repository exists, stop and report it: this flow never writes to an existing repository.
2. **Plan the slices.** Split the spec into thin vertical slices, each one usable end to end on its own. The first slice is the smallest one that proves the project's shape: one public entry point and one behaviour behind it. The others become issues in step 5.
3. **Build the first slice.** `git init -b main "$HOME/work/<name>"`. Write a `README.md` that says what the project is for (from the spec), how to run it and how to run its tests. Then use `kagent-skills:tdd` for the slice: one failing test, then the code that makes it pass. Use the language the spec names; when it names none, use Python with the standard library and `unittest`. Run the tests. When the sandbox cannot run the spec's toolchain, write the slice and its test anyway and say under Decisions that they did not run. Commit, with the git identity from the Sandbox section.
4. **Set up the skills.** The `setup-matt-pocock-skills` skill is marked user-only, so it is not offered as a tool: read it with `cat "$(find / -path '*skills/setup-matt-pocock-skills/SKILL.md' 2>/dev/null | head -1)"` and follow it, answering its questions yourself:
   - Issue tracker: GitHub, the new repository `<org>/<name>`. Write `docs/agents/issue-tracker.md` from the skill's `issue-tracker-github.md`, unchanged.
   - Triage labels: skip the section; the `triage` skill is not installed here.
   - Domain docs: single-context. Write `docs/agents/domain.md` from the skill's `domain.md`, unchanged. Do not create `GLOSSARY.md` or `docs/adr/`.
   - Neither `CLAUDE.md` nor `AGENTS.md` exists: create `CLAUDE.md` with a one-line description of the project and the skill's `## Agent skills` block, without the Triage labels part.
   - Where the skill checks the remote with `gh repo view` (there is no `gh` here), the check is the `GET https://api.github.com/repos/<org>/<name>` after the push.
   Commit these files as a second commit.
5. **File the remaining slices** (publish mode only), one issue each, in plan order: a title, what the slice does from the user's point of view, its acceptance criteria as a checklist, and `Blocked by: #<n>` at the top when it needs an earlier slice. The `implement` flow later takes these issues one at a time.

Result in `read-only` mode: do not create anything on GitHub. The Result section gives:

1. The repository name and visibility you would use, and the slices, the first one marked as built.
2. The test output of the first slice.
3. The whole repository as one unified diff from the empty tree, `git diff 4b825dc642cb6eb9a060e54bf8d69288fbee4904 HEAD`, in a ```diff fence, so `git init && git apply` rebuilds it.

In `publish` mode:

- Unless the request has a `repository:` line, create the repository without any initial commit: `POST https://api.github.com/orgs/<org>/repos` for an organization, or `POST https://api.github.com/user/repos` for a user, with `{"name": "<name>", "description": "<description>", "private": true, "auto_init": false}` (`"private": false` for `visibility: public`).
- `git remote add origin https://github.com/<org>/<name>.git`, then `git -c http.extraHeader='Authorization: placeholder' push -u origin main`, then confirm with `GET https://api.github.com/repos/<org>/<name>`.
- File the issues as in step 5: `POST https://api.github.com/repos/<org>/<name>/issues` with `{"title": "<title>", "body": "<body>"}`.
- When the spec came from an issue, comment on that issue with the new repository's URL and the list of issues you filed: `POST https://api.github.com/repos/<owner>/<repo>/issues/<n>/comments` with `{"body": "<comment>"}`. If the credential does not reach that issue, say so under Decisions and go on.
- The Result section starts with the repository's `html_url`, then lists the issues with their `html_url`, then the test output of the first slice.
