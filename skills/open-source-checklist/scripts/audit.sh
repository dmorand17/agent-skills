#!/usr/bin/env bash
set -euo pipefail

# Script: audit.sh
# Description: Mechanical open-source readiness checks for a git repo. Prints one
#              line per check: PASS, WARN, FAIL or INFO, then a count.

DEPENDENCIES=(git)
SCRIPT_NAME=$(basename "$0")

FAILS=0
WARNS=0
LOCAL_SCAN=false

log_info()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] INFO  $*"; }
log_warn()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] WARN  $*"; }
log_error() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR $*" >&2; }

function usage() {
    cat <<EOF

Mechanical open-source readiness checks for a git repo: community files, .env
handling, workflow permissions and action pinning, secrets in history, commit
trailers and tags, GitHub settings and the package registry name.

Usage: ${SCRIPT_NAME} [OPTIONS]

Options:
    -r, --repo  <dir>    Repository to audit (default: current directory)
    -h, --help           Show this help message

Dependencies: ${DEPENDENCIES[*]}
Optional: gh (GitHub settings), gitleaks or trufflehog (secret scan), curl and python3 (registries)

Examples:
    ${SCRIPT_NAME}
    ${SCRIPT_NAME} --repo ../my-project

EOF
    exit 0
}

function main() {
    local repo="."

    while [[ $# -gt 0 ]]; do
        case "$1" in
        -r | --repo) repo="$2"; shift 2 ;;
        -h | --help) usage ;;
        *)
            log_error "Unknown option: $1"
            usage
            ;;
        esac
    done

    exit_on_missing_tools "${DEPENDENCIES[@]}"
    cd "$repo"
    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        log_error "Not a git repository: $repo"
        exit 1
    fi

    echo "== Files"
    check_files
    echo "== Secrets and .env"
    check_env
    check_secrets
    echo "== Workflows"
    check_workflows
    echo "== History"
    check_history
    echo "== GitHub"
    check_github
    echo "== Package registry"
    check_registry

    echo "== Result: ${FAILS} fail, ${WARNS} warn"
}

function report() {
    local level="$1"
    shift
    printf '%-5s %s\n' "$level" "$*"
    case "$level" in
    FAIL) FAILS=$((FAILS + 1)) ;;
    WARN) WARNS=$((WARNS + 1)) ;;
    esac
}

function check_files() {
    local file
    for file in README.md LICENSE CHANGELOG.md CONTRIBUTING.md SECURITY.md .gitignore; do
        if [[ -n "$(git ls-files -- "$file")" ]]; then
            report PASS "$file is tracked"
        elif [[ "$file" == "README.md" || "$file" == "LICENSE" ]]; then
            report FAIL "$file is missing"
        else
            report WARN "$file is missing"
        fi
    done
    if [[ -n "$(git ls-files -- .github/dependabot.yml .github/renovate.json renovate.json)" ]]; then
        report PASS "dependency updates are configured (Dependabot or Renovate)"
    else
        report WARN "no .github/dependabot.yml or renovate.json"
    fi
    if [[ -n "$(git ls-files -- .github/dependabot.yml)" ]]; then
        if [[ -n "$(git ls-files -- .github/release.yml .github/release.yaml)" ]] &&
            grep -q 'dependencies' .github/release.y*ml; then
            report PASS ".github/release.yml keeps Dependabot updates out of release notes"
        else
            report WARN "no .github/release.yml excluding the 'dependencies' label; release notes will list every Dependabot update"
        fi
    fi
}

function check_env() {
    local tracked
    tracked=$(git ls-files | grep -E '(^|/)\.env(\..+)?$' | grep -vE '\.(example|sample|template)$' || true)
    if [[ -n "$tracked" ]]; then
        report FAIL "tracked env files: $(tr '\n' ' ' <<<"$tracked")"
    else
        report PASS "no .env files are tracked"
    fi
    if git check-ignore -q .env; then
        report PASS ".env is ignored"
    else
        report FAIL ".env is not in .gitignore"
    fi
}

function check_secrets() {
    if command -v gitleaks &>/dev/null; then
        LOCAL_SCAN=true
        if gitleaks detect --source . --no-banner --redact &>/dev/null; then
            report PASS "gitleaks found no secrets in the history"
        else
            report FAIL "gitleaks found possible secrets; run: gitleaks detect --source . --redact -v"
        fi
    elif command -v trufflehog &>/dev/null; then
        LOCAL_SCAN=true
        local found
        found=$(trufflehog git "file://$PWD" --no-update --json 2>/dev/null | grep -c '"SourceMetadata"' || true)
        if [[ "$found" -eq 0 ]]; then
            report PASS "trufflehog found no secrets in the history"
        else
            report FAIL "trufflehog found ${found} possible secrets; run: trufflehog git file://. --no-update"
        fi
    else
        report INFO "no local secret scanner; relying on GitHub secret scanning (see == GitHub)"
    fi
}

function check_workflows() {
    local workflows
    workflows=$(git ls-files -- '.github/workflows/*.yml' '.github/workflows/*.yaml')
    if [[ -z "$workflows" ]]; then
        report INFO "no GitHub Actions workflows"
        return
    fi
    local wf unpinned
    while IFS= read -r wf; do
        if grep -qE '^permissions:' "$wf"; then
            report PASS "$wf sets top-level permissions"
        else
            report WARN "$wf has no top-level permissions (add: permissions: contents: read)"
        fi
        unpinned=$(grep -oE 'uses:[[:space:]]*[^[:space:]#]+' "$wf" | sed -E 's/uses:[[:space:]]*//' |
            grep -vE '^(\./|docker://)' | grep -vE '@[0-9a-f]{40}$' | sort -u | tr '\n' ' ' || true)
        if [[ -n "$unpinned" ]]; then
            report WARN "$wf actions not pinned to a commit SHA: ${unpinned}"
        else
            report PASS "$wf pins every action to a commit SHA"
        fi
    done <<<"$workflows"
}

function check_history() {
    if ! git rev-parse -q --verify HEAD &>/dev/null; then
        report INFO "no commits yet"
        return
    fi
    # What goes public is what the remote holds; fall back to HEAD before the first push.
    # macOS ships bash 3.2, which has no mapfile.
    local -a refs=()
    local ref
    while IFS= read -r ref; do
        refs+=("$ref")
    done < <(git for-each-ref --format='%(refname)' refs/remotes/origin)
    local scope="origin's branches"
    if [[ ${#refs[@]} -eq 0 ]]; then
        refs=(HEAD)
        scope="HEAD (nothing pushed yet)"
    fi
    local commits trailers tags local_only
    commits=$(git rev-list --count "${refs[@]}")
    report INFO "${commits} commits on ${scope}; review them if the history will go public"
    trailers=$(git log --format=%B "${refs[@]}" | grep -ciE '^co-authored-by:' || true)
    if [[ "$trailers" -gt 0 ]]; then
        report WARN "${trailers} Co-Authored-By trailers on ${scope}"
    else
        report PASS "no Co-Authored-By trailers on ${scope}"
    fi
    tags=$(git tag | tr '\n' ' ')
    report INFO "local tags: ${tags:-none} (only tags you push go public)"
    local_only=$(git for-each-ref --format='%(refname:short)' refs/heads |
        while read -r branch; do
            git rev-parse -q --verify "refs/remotes/origin/${branch}" &>/dev/null || echo "$branch"
        done | tr '\n' ' ')
    [[ -n "$local_only" ]] && report INFO "local-only branches (not checked): ${local_only}"
    git remote -v | awk '$3 == "(push)" { print "INFO  remote " $1 ": " $2 }'
}

function check_github() {
    if ! command -v gh &>/dev/null; then
        report WARN "gh not installed; GitHub settings not checked"
        return
    fi
    local slug
    if ! slug=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null); then
        report WARN "no GitHub repo for this remote; GitHub settings not checked"
        return
    fi
    local info
    info=$(gh api "repos/${slug}" --jq '[.visibility, .default_branch, .description // "", (.topics | length),
        .allow_auto_merge, .allow_merge_commit, .allow_rebase_merge, .delete_branch_on_merge,
        (.security_and_analysis.secret_scanning.status // "unknown"),
        (.security_and_analysis.secret_scanning_push_protection.status // "unknown")] | @tsv')
    local visibility branch description topics auto merge rebase delete scanning push
    IFS=$'\t' read -r visibility branch description topics auto merge rebase delete scanning push <<<"$info"
    report INFO "${slug} is ${visibility}; default branch ${branch}"
    if [[ -n "$description" ]]; then report PASS "description is set"; else report WARN "no repo description"; fi
    if [[ "$topics" -gt 0 ]]; then report PASS "${topics} topics set"; else report WARN "no repo topics"; fi

    local rules
    rules=$(gh api "repos/${slug}/rules/branches/${branch}" --jq '[.[].type] | join(" ")' 2>/dev/null || true)
    if [[ "$rules" == *pull_request* && "$rules" == *required_status_checks* ]]; then
        report PASS "${branch} requires a pull request and status checks (${rules})"
    else
        report WARN "${branch} rules are incomplete: ${rules:-none} (want pull_request, required_status_checks, non_fast_forward, deletion)"
    fi
    if [[ "$merge" == "false" && "$rebase" == "false" ]]; then
        report PASS "squash merges only"
    else
        report INFO "merge commits allowed: ${merge}, rebase merges allowed: ${rebase}"
    fi
    report INFO "auto-merge allowed: ${auto}; delete branch on merge: ${delete}"
    if [[ "$scanning" == "enabled" ]]; then
        report PASS "secret scanning enabled"
        local alerts
        if alerts=$(gh api --paginate "repos/${slug}/secret-scanning/alerts?state=open&per_page=100" \
            --jq '.[].number' 2>/dev/null | wc -l | tr -d ' '); then
            if [[ "$alerts" -eq 0 ]]; then
                report PASS "no open secret scanning alerts"
            else
                report FAIL "${alerts} open secret scanning alerts; review them under Security > Secret scanning"
            fi
        else
            report INFO "could not read secret scanning alerts (needs repo admin or security manager)"
        fi
    elif [[ "$LOCAL_SCAN" == "false" ]]; then
        report WARN "history not scanned: secret scanning is ${scanning} and no local scanner; GitHub scans once the repo is public, or run gitleaks first"
    else
        report WARN "secret scanning: ${scanning} (enable after the repo is public)"
    fi
    if [[ "$push" == "enabled" ]]; then
        report PASS "push protection enabled"
    else
        report WARN "push protection: ${push} (enable after the repo is public)"
    fi
    local reporting
    reporting=$(gh api "repos/${slug}/private-vulnerability-reporting" --jq .enabled 2>/dev/null || true)
    if [[ "$reporting" == "true" ]]; then
        report PASS "private vulnerability reporting enabled"
    else
        report WARN "private vulnerability reporting is off (enable after the repo is public)"
    fi
}

function check_registry() {
    if ! command -v curl &>/dev/null; then
        report WARN "curl not installed; package registries not checked"
        return
    fi
    local name versions
    if [[ -f pyproject.toml ]]; then
        name=$(sed -nE 's/^name[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' pyproject.toml | head -1)
        if [[ -n "$name" ]]; then
            versions=$(curl -fsS "https://pypi.org/pypi/${name}/json" 2>/dev/null |
                python3 -c 'import json, sys; print(" ".join(sorted(json.load(sys.stdin)["releases"])))' 2>/dev/null || true)
            if [[ -n "$versions" ]]; then
                report WARN "PyPI already has '${name}' (versions: ${versions}); confirm who owns it, and that the next version is higher"
            else
                report INFO "PyPI has no project named '${name}'"
            fi
        fi
    fi
    if [[ -f package.json ]]; then
        name=$(sed -nE 's/^[[:space:]]*"name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' package.json | head -1)
        if [[ -n "$name" ]] && curl -fsS "https://registry.npmjs.org/${name}" &>/dev/null; then
            report WARN "npm already has '${name}'; confirm who owns it"
        elif [[ -n "$name" ]]; then
            report INFO "npm has no package named '${name}'"
        fi
    fi
}

function exit_on_missing_tools() {
    for cmd in "$@"; do
        if ! command -v "$cmd" &>/dev/null; then
            log_error "Required tool '$cmd' is not installed or not in PATH"
            exit 1
        fi
    done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
    exit 0
fi
