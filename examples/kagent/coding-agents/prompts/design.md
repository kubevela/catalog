## Flow: design (a topic and a repository URL)

Use the skill `kagent-skills:design-doc` to write the design document for the topic, from what the repository actually contains. Its `template.html` is in the skill's folder.

Result in `read-only` mode: the Result section holds the whole HTML file, from `<!DOCTYPE html>` to `</html>`, and nothing after it. The caller saves exactly that span to a file, so a page cut short is lost: if the page is long, shorten its text rather than its markup.

In `publish` mode: commit `docs/design/<slug>.html` on branch `coder/design-<slug>`, `git push origin <branch>`, then open a pull request, `POST https://api.github.com/repos/<owner>/<repo>/pulls` with `{"title", "head": "<branch>", "base": "<default branch>", "body"}`. Once it is merged, GitHub Pages serves the file. The Result section then gives the pull request's `html_url` instead of the page.
