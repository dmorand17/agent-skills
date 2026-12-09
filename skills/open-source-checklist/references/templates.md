# Templates

Starting points. Replace `OWNER/REPO`, the tools and the commands with the
project's own.

## SECURITY.md

```markdown
# Security policy

## Reporting a vulnerability

Do not open a public issue. Report it privately through GitHub: open the
repository's **Security** tab and choose **Report a vulnerability**. Include the
version, what an attacker could do, and the steps to reproduce it. Never include
real personal data or live credentials.

You will get a reply within a few working days. Once a fix is released, the
advisory is published with credit to the reporter, unless you ask otherwise.

## Supported versions

Only the latest release receives security fixes.
```

The "Report a vulnerability" button needs private vulnerability reporting,
which GitHub offers on public repos:
`gh api -X PUT repos/OWNER/REPO/private-vulnerability-reporting`.

## CONTRIBUTING.md

Sections, in this order:

1. **Intro:** contributions welcome; security issues go through `SECURITY.md`.
2. **Set up:** tools; fork (`gh repo fork OWNER/REPO --clone`), maintainers
   clone; install and check commands (`just sync`, `just check`).
3. **Making a change:** every change goes through a pull request.
   ```bash
   git switch -c fix/short-description      # feat/, fix/, docs/ or chore/
   just check
   git add -A && git commit -m "fix(scope): short description"
   git push -u origin fix/short-description
   gh pr create --fill
   ```
   CI must pass; pull requests are squash-merged. Maintainers can queue the
   merge with `gh pr merge --squash --delete-branch --auto`.
4. **Pull requests:** tests, a changelog entry under `Unreleased` for changes
   users can see (none for Dependabot's updates), docs in the same pull
   request, Conventional Commits.
5. **Project rules:** the invariants a change must keep (from `AGENTS.md` or
   `CLAUDE.md`).
6. **Releasing:** maintainers only; bump the version and changelog in a pull
   request, then `gh release create v<version> --generate-notes` from `main`.

Keep the README's Development section to setup and a link to `CONTRIBUTING.md`.

## Ruleset on the default branch

Required checks use the job's full name, including the matrix value
(`check (3.13)`). `integration_id` 15368 is GitHub Actions. Use 0 approvals
while there is one maintainer: nobody can approve their own pull request.

```bash
gh api -X POST repos/OWNER/REPO/rulesets --input - <<'JSON'
{
  "name": "main",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": false, "require_last_push_approval": false,
        "required_review_thread_resolution": false } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [ { "context": "check", "integration_id": 15368 } ] } }
  ]
}
JSON
```

A ruleset created in the UI with no target branch protects nothing. Check it
with `gh api repos/OWNER/REPO/rules/branches/main`.

Optional repo settings that match a squash-only workflow:

```bash
gh api -X PATCH repos/OWNER/REPO -F allow_merge_commit=false -F allow_rebase_merge=false \
  -F allow_auto_merge=true -F delete_branch_on_merge=true
```

## .github/dependabot.yml

Swap `uv` for the project's ecosystem (`npm`, `pip`, `gomod`, ...).

```yaml
version: 2
updates:
  - package-ecosystem: "uv"
    directory: "/"
    schedule:
      interval: "weekly"
    # Wait a week after a release, so a broken or compromised one can be pulled first.
    cooldown:
      default-days: 7
    groups:
      dependencies:
        update-types: ["minor", "patch"]
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
    cooldown:
      default-days: 7
    groups:
      actions:
        update-types: ["minor", "patch"]
```

## .github/workflows/dependabot-auto-merge.yml

Queues minor and patch updates to squash-merge once the required checks pass.
It needs the ruleset: without required checks, auto-merge merges at once.
Majors, and updates that change the manifest's dependency ranges, wait for a
person. Pin `fetch-metadata` to the commit of its latest release:
`gh api repos/dependabot/fetch-metadata/releases/latest --jq .tag_name`, then
`gh api repos/dependabot/fetch-metadata/git/ref/tags/<tag> --jq .object.sha`.

```yaml
name: Dependabot auto-merge

on: pull_request

permissions:
  contents: read

jobs:
  auto-merge:
    if: github.event.pull_request.user.login == 'dependabot[bot]'
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - id: metadata
        uses: dependabot/fetch-metadata@<sha> # <tag>
      - name: Queue the merge
        if: steps.metadata.outputs.update-type != 'version-update:semver-major'
        env:
          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
          PR_URL: ${{ github.event.pull_request.html_url }}
        run: |
          files=$(gh pr diff "$PR_URL" --name-only)
          if grep -qx 'pyproject.toml' <<< "$files"; then
            echo "This update changes pyproject.toml; leaving it for review."
            exit 0
          fi
          gh pr merge "$PR_URL" --auto --squash
```

Dependabot pull requests opened before this workflow reached the default
branch are not picked up; comment `@dependabot recreate` on them.

## .github/release.yml

Keeps Dependabot's updates out of `gh release create --generate-notes`.
Dependabot labels every update `dependencies`.

```yaml
changelog:
  exclude:
    labels:
      - dependencies
```

## Releases and dependency updates

For a library, what users install comes from the ranges in the manifest
(`pyproject.toml`, `package.json`), not from the lock file. So:

| Change | Changelog entry and release? |
| --- | --- |
| Lock file or GitHub Actions only | No. It ships with the next release, unmentioned. |
| Dev tools and demo dependencies | No |
| A runtime range in the manifest changes | Yes: users' installs change |
| A security fix in a runtime dependency | Only when the range blocks the fixed version, or to force it by raising the minimum |

Put the rule in `CONTRIBUTING.md`: a changelog entry for changes users can see;
none for Dependabot's updates. Avoid upper bounds on runtime dependencies:
they make users wait for a release to get fixes. For an application, which
ships its lock file, every dependency update is a change users get.
