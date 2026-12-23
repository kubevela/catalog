---
name: design-doc
description: Write a design document for a repository as one self-contained HTML file (tabbed page, Overview / Design / Operations / History). Use when asked for a design doc, design write-up or architecture page about a repo or a topic in it.
---

# Design doc

A design doc is one HTML page that describes a service or a planned change: what it
is, how it is designed, how it runs, and how it got here. `template.html` in this
folder is the page shell: CSS (teal accent, light and dark), the sticky tab bar, the
tab script, and one example of every component.

The file must open from disk with no network: no external scripts, fonts, styles or
images. Diagrams are plain text inside `<pre class="diagram">`.

## Steps

1. **Gather the facts.** Clone the repo (or use the clone you already have) and read
   its README, docs, ADRs, tests and `git log`. Every number carries its date or
   commit, and every claim says whether it was verified (you ran it or read it in code)
   or only expected. Done when each figure on the page can be traced to a file, a
   commit or a command you ran.
2. **Choose the tabs.** Overview first and History last, always. Between them, as few
   content tabs as the topic needs: Design and Operations for a single service. Done
   when no tab has fewer than two sections.
3. **Fill the shell.** Copy `template.html` to `docs/design/<slug>.html` in the clone,
   where `<slug>` is the topic in lower-case words joined by `-`. Replace every
   `{{...}}`; text taken from the repository (names, code, logs, diagrams) is escaped,
   `&`, `<` and `>` written `&amp;`, `&lt;` and `&gt;`, and `"` as `&quot;` inside an
   attribute. Delete example rows and sections that have nothing to say. A tab is a
   `<button class="tab" data-tab="x">` plus a `<div class="panel" id="tab-x">`; the
   script reads the tabs from the page, so adding or removing one needs no script
   change. Done when `grep -c '{{' docs/design/<slug>.html` prints 0, each `data-tab`
   has a matching `id="tab-…"`, and `grep -nE '(src|href)="https?://' docs/design/<slug>.html`
   lists only links the reader clicks (`<a href>`), never a loaded resource. The
   template's Content-Security-Policy blocks loaded resources anyway; keep it.
4. **Hand it over** as the system prompt says for the current mode.

## What goes where

| Tab | Sections |
|---|---|
| Overview | Summary: headline stats, four cards (how it works, how to use it, who gets in, how good it is), a status table dated "State on YYYY-MM-DD" with pills. Then the verdict box (what is built, what changes, what is left) and the rollout phases. |
| Design | Why this and not the alternatives, scope, architecture (one `<figure><pre class="diagram">` plus cards per layer), interface (functions, commands or routes), security, and a Decisions table with one row per decision, linked to the file or commit that records it. |
| Operations | Data flow, where it runs and what has gone wrong, the quality gate (tests, with the command and the result you saw), and a Measured table. |
| History | `ol.hist`, newest first. Each entry is a date, a kind and a title. **Design** entries record a change to the code, with commit or PR links. **Page** entries record a change to the page only. |

Pills: `ok` for done or measured, `part` for open or partly done, `no` for not started.

For a proposed change rather than an existing service, keep the tabs: Overview says
what is proposed and why, Design how, Operations how it will be tested and rolled out,
and History the commits it builds on.
