---
name: open-source-checklist
description: >
  Audit a repository before it goes public and report what to fix: secrets and
  internal names in files and history, fixture data, community files (LICENSE,
  CONTRIBUTING, SECURITY), CI token permissions and action pinning, branch
  rulesets, Dependabot, GitHub security settings and package registry names.
  Use when the user wants to open source a repo, make a repo public, check
  open-source readiness, or asks "what do I need before publishing this repo".
user-invocable: true
argument-hint: "[repo path]"
---

# open-source-checklist

Audit a repo for open-source readiness, report a prioritized checklist, then
fix what the user picks. The audit changes nothing.

## Rules

- **Report first.** Make no change until the user picks what to fix.
- **Confirm each outward action by name** before doing it: changing visibility,
  force-pushing, rewriting history, moving or deleting tags, changing repo
  settings or rulesets, and anything on a package registry.
- **Never print a secret.** Report its file, line and type only. A secret that
  was ever committed must be rotated; removing it from the files is not enough.
- **Public docs name no internal consumer**, workspace, tenant or customer.

## Workflow

### 1. Run the mechanical checks

```bash
<this skill's directory>/scripts/audit.sh --repo <path>
```

It prints `PASS`, `WARN`, `FAIL` or `INFO` per check: community files, `.env`
handling, a gitleaks or trufflehog scan of the history, workflow `permissions:`
and SHA pinning, commit trailers and tags on what the remote holds, GitHub
settings (visibility, ruleset, merge methods, secret scanning, push protection,
private vulnerability reporting) and whether the package name is taken on PyPI
or npm. Without gitleaks or trufflehog, the audit relies on GitHub secret
scanning and reports its open alerts. GitHub scans only once secret scanning
is on, which for a free repo means once it is public. A secret found then is
already exposed, so for a private repo suggest `brew install gitleaks` to scan
first.

### 2. Do the checks a script cannot

- **Internal details.** List every URL and host, and search for the org,
  company, workspace and tenant names, internal hostnames and account ids:
  ```bash
  git grep -hoIE 'https?://[^ )"<>]+' | sed -E 's#(https?://[^/]+).*#\1#' | sort | uniq -c | sort -rn
  git grep -nIiE '<org>|<company>|internal|corp|\.local\b|192\.168\.|10\.[0-9]+\.[0-9]+'
  ```
  Look hardest at test fixtures and recorded responses: they often carry real
  workspace paths (`w/<company>/<project>`). Replace them with placeholders
  (`w/example/sandbox`, `example.org`).
- **Data.** Fixtures and examples must hold made-up data only: no real people,
  customers, patients or credentials.
- **Ownership.** Copyright holder in `LICENSE`, `authors` in the manifest, and
  every URL that names a previous owner (manifest URLs, README, changelog links,
  git remote).
- **License.** Ask which license the org uses; check its other repos with
  `gh repo list <org> --json name,licenseInfo`. Keep the manifest's license
  field and classifiers in step.
- **Docs.** The README installs from a source that works today, has a
  Limitations section, and, in a regulated domain (health, finance), says the
  project is not a compliance product. Docs name no internal consumer.
- **History.** Decide with the user: keep it if clean, or squash to one commit
  while the repo is still private. Look for trailers (`Co-Authored-By`) and
  secrets. After a squash, move every tag and delete old local tags so
  `git push --tags` cannot publish them. GitHub may serve an unreachable
  commit by SHA until it is cleaned up; ask GitHub Support to purge one that
  held a secret.
- **Releases.** Lock-file and CI updates from Dependabot need no changelog
  entry and no release; a change to a runtime range in the manifest does. See
  "Releases and dependency updates" in [templates.md](references/templates.md).
- **Package name.** If the registry already has the name: version numbers can
  never be reused, even after deletion. Prefer handing the project to the org
  and yanking old releases over deleting it, which frees the name for anyone.
  Until registry access is sorted, turn the publish job off (`if: false` with
  a comment) and document installing from a git tag.

### 3. Report

List every item to fix in three tiers, MUST, SHOULD and OPTIONAL, in that
order. Each tier is a `##` heading followed by one markdown table with the
columns `#`, `Finding`, `Type`, `Evidence` and `Fix`, as in the example below.
Never a bullet list, and no findings outside the tables. Settings for the
owner go in the same tiers as repo changes; the Type column tells them apart.
Number the items once across all three tiers, most important first within
each, so the user can pick them by number. For each: what, the evidence
(`file:line` or the command output), and the fix. For a setting, the fix is
the UI path and the `gh` command.

```markdown
## MUST
| # | Finding | Type | Evidence | Fix |
| --- | --- | --- | --- | --- |
| 1 | Company workspace path in fixtures | Repo | tests/fixtures/*.json | Replace with `w/example/sandbox` |
| 2 | Secret scanning off | Setting | audit.sh | Settings → Security → Secret scanning; `gh api -X PATCH repos/OWNER/REPO -f "security_and_analysis[secret_scanning][status]=enabled"` |

## SHOULD
| # | Finding | Type | Evidence | Fix |
| --- | --- | --- | --- | --- |
| 3 | ... | | | |

## OPTIONAL
| # | Finding | Type | Evidence | Fix |
| --- | --- | --- | --- | --- |
| 4 | ... | | | |
```

- **MUST** (do before or right after going public): secrets, internal
  names, real data, no LICENSE, unwanted history or trailers, secret scanning
  and push protection.
- **SHOULD:** community files, `.env` in `.gitignore`, CI `permissions:`,
  SHA pinning, Dependabot with `.github/release.yml` so its updates stay out
  of release notes, changelog entry, docs, the ruleset, private vulnerability
  reporting, the registry name.
- **OPTIONAL:** code of conduct, issue templates, `CODEOWNERS`, topics, merge
  methods, delete branch on merge.

Leave out a tier that has no items. End by asking which numbers to fix.

### 4. Fix what the user picks

- Repo changes go on a branch (`chore/open-source-prep`), then a pull request.
  Use [templates.md](references/templates.md) for `SECURITY.md`,
  `CONTRIBUTING.md`, the ruleset, Dependabot and its auto-merge workflow.
- Run the project's checks after the changes, then re-run `audit.sh`.
- For settings, give the command and run it only after the user confirms it.

### 5. Going public, in order

1. Clean the contents and merge the fixes.
2. Squash the history, if chosen, and move the tags. Do this before the
   ruleset, which blocks force-pushes.
3. Create the ruleset on the default branch.
4. Make the repo public (the owner does this, or confirms it).
5. Turn on secret scanning, push protection and private vulnerability
   reporting. They need a public repo or a paid plan.
6. Tag and release, then check that the README's install command works from
   a clean environment.
