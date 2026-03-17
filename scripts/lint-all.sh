#!/usr/bin/env bash
###############################################################################
# lint-all.sh — One-shot syntax / lint check for the entire project
#
# Checks:
#   1. Terraform   — fmt -check + validate (per module)
#   2. Helm        — helm lint (per chart)
#   3. Ansible     — ansible-playbook --syntax-check (per playbook)
#   4. YAML        — yamllint (if installed)
#   5. Jenkinsfile — basic brace/paren balance check
#
# Usage:
#   ./scripts/lint-all.sh                    # run everything
#   ./scripts/lint-all.sh terraform helm     # run only specified checks
#
# Exit code: 0 = all passed, 1 = at least one failure
###############################################################################
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

PASS=0
FAIL=0
SKIP=0
RESULTS=()

# ── helpers ──────────────────────────────────────────────────────────────────
record_pass() { ((PASS++)); RESULTS+=("${GREEN}✓ $1${NC}"); }
record_fail() { ((FAIL++)); RESULTS+=("${RED}✗ $1${NC}"); }
record_skip() { ((SKIP++)); RESULTS+=("${YELLOW}⊘ $1 (skipped — tool not found)${NC}"); }

section() { echo -e "\n${CYAN}━━━ $1 ━━━${NC}"; }

should_run() {
  local check="$1"; shift
  [[ $# -eq 0 ]] && return 0
  for arg in "$@"; do [[ "$arg" == "$check" ]] && return 0; done
  return 1
}

REQUESTED=("$@")

# ── 1. Terraform ─────────────────────────────────────────────────────────────
if should_run "terraform" "${REQUESTED[@]+"${REQUESTED[@]}"}"; then
  section "Terraform"
  if command -v terraform &>/dev/null; then

    # fmt check
    echo "  ▸ terraform fmt -check"
    if terraform fmt -check -recursive terraform/ >/dev/null 2>&1; then
      record_pass "terraform fmt"
    else
      echo -e "    ${RED}Formatting issues. Run: terraform fmt -recursive terraform/${NC}"
      record_fail "terraform fmt"
    fi

    # validate root module
    echo "  ▸ terraform validate (root)"
    if (cd terraform && terraform init -backend=false -input=false -no-color >/dev/null 2>&1) && \
       (cd terraform && terraform validate -no-color 2>&1); then
      record_pass "terraform validate (root)"
    else
      record_fail "terraform validate (root)"
    fi

    # validate each sub-module
    for mod_dir in terraform/modules/*/; do
      mod_name="$(basename "$mod_dir")"
      echo "  ▸ terraform validate (module: $mod_name)"
      if (cd "$mod_dir" && terraform init -backend=false -input=false -no-color >/dev/null 2>&1) && \
         (cd "$mod_dir" && terraform validate -no-color 2>&1); then
        record_pass "terraform validate (module: $mod_name)"
      else
        record_fail "terraform validate (module: $mod_name)"
      fi
    done

  else
    record_skip "terraform"
  fi
fi

# ── 2. Helm ──────────────────────────────────────────────────────────────────
if should_run "helm" "${REQUESTED[@]+"${REQUESTED[@]}"}"; then
  section "Helm"
  if command -v helm &>/dev/null; then
    for chart_dir in kubernetes/charts/*/; do
      chart_name="$(basename "$chart_dir")"
      echo "  ▸ helm lint ($chart_name)"
      if helm lint "$chart_dir" 2>&1; then
        record_pass "helm lint ($chart_name)"
      else
        record_fail "helm lint ($chart_name)"
      fi
    done
  else
    record_skip "helm"
  fi
fi

# ── 3. Ansible ───────────────────────────────────────────────────────────────
if should_run "ansible" "${REQUESTED[@]+"${REQUESTED[@]}"}"; then
  section "Ansible"
  if command -v ansible-playbook &>/dev/null; then
    for pb in ansible/playbooks/*.yml; do
      pb_name="$(basename "$pb")"
      echo "  ▸ ansible-playbook --syntax-check ($pb_name)"
      if (cd ansible && ansible-playbook --syntax-check "playbooks/$pb_name" 2>&1); then
        record_pass "ansible syntax ($pb_name)"
      else
        record_fail "ansible syntax ($pb_name)"
      fi
    done

    if command -v ansible-lint &>/dev/null; then
      echo "  ▸ ansible-lint"
      if (cd ansible && ansible-lint 2>&1); then
        record_pass "ansible-lint"
      else
        record_fail "ansible-lint"
      fi
    else
      record_skip "ansible-lint (pip install ansible-lint)"
    fi
  else
    record_skip "ansible"
  fi
fi

# ── 4. YAML ──────────────────────────────────────────────────────────────────
if should_run "yaml" "${REQUESTED[@]+"${REQUESTED[@]}"}"; then
  section "YAML"
  if command -v yamllint &>/dev/null; then
    echo "  ▸ yamllint"
    yaml_files=$(find ansible kubernetes -name '*.yml' -o -name '*.yaml' 2>/dev/null)
    if echo "$yaml_files" | xargs yamllint -d relaxed 2>&1; then
      record_pass "yamllint"
    else
      record_fail "yamllint"
    fi
  else
    record_skip "yamllint (pip install yamllint)"
  fi
fi

# ── 5. Jenkinsfile ───────────────────────────────────────────────────────────
if should_run "jenkins" "${REQUESTED[@]+"${REQUESTED[@]}"}"; then
  section "Jenkinsfile"
  for jf in jenkins/pipelines/Jenkinsfile.*; do
    jf_name="$(basename "$jf")"
    echo "  ▸ basic syntax check ($jf_name)"
    open_braces=$(grep -o '{' "$jf" | wc -l | tr -d ' ')
    close_braces=$(grep -o '}' "$jf" | wc -l | tr -d ' ')
    open_parens=$(grep -o '(' "$jf" | wc -l | tr -d ' ')
    close_parens=$(grep -o ')' "$jf" | wc -l | tr -d ' ')
    if [[ "$open_braces" -ne "$close_braces" ]] || [[ "$open_parens" -ne "$close_parens" ]]; then
      echo -e "    ${RED}Unbalanced braces/parens: { $open_braces/$close_braces  ( $open_parens/$close_parens${NC}"
      record_fail "jenkinsfile ($jf_name)"
    else
      record_pass "jenkinsfile ($jf_name)"
    fi
  done
fi

# ── Summary ──────────────────────────────────────────────────────────────────
section "Summary"
for r in "${RESULTS[@]}"; do
  echo -e "  $r"
done
echo ""
echo -e "  ${GREEN}Passed: $PASS${NC}  ${RED}Failed: $FAIL${NC}  ${YELLOW}Skipped: $SKIP${NC}"

if [[ $FAIL -gt 0 ]]; then
  echo -e "\n${RED}✗ Lint checks failed.${NC}"
  exit 1
else
  echo -e "\n${GREEN}✓ All lint checks passed!${NC}"
  exit 0
fi
