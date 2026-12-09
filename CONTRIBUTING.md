# Contributing

Contributions are welcome. Report security issues through
[SECURITY.md](SECURITY.md), not a public issue.

## Set up

```bash
gh repo fork dmorand17/ai-extensions --clone
cd ai-extensions
```

Symlink the skill you are working on into `~/.claude/skills/` (see the
README's Installation section) and try it in Claude Code.

## Making a change

Every change goes through a pull request.

```bash
git switch -c feat/short-description      # feat/, fix/, docs/ or chore/
git add -A && git commit -m "feat(skill-name): short description"
git push -u origin feat/short-description
gh pr create --fill
```

Use [Conventional Commits](https://www.conventionalcommits.org/), with the
skill, agent or hook name as the scope.

## Adding a skill

- One directory per skill under `skills/`, with a `SKILL.md` whose frontmatter
  has `name` (matching the directory) and a `description` that says when to
  use it.
- Put templates, references and scripts beside `SKILL.md` and link them from it.
- Add a row to the README's Skills table.
- If the skill is adapted from someone else's work, credit it in the README and,
  if its license requires, add its notice to
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- No secrets, internal hostnames or real customer data in examples.
