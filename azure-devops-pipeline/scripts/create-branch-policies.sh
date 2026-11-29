#!/usr/bin/env bash
# =============================================================================
# scripts/create-branch-policies.sh
#
# Protects `main`: nobody can merge a pull request that does not build, does not
# pass its unit tests, or has no reviewer. This is the enforcement half of the
# "branching strategy" requirement in docs/branching-and-commits.md.
#
# Usage (from your own machine, once the readme.md sections
# "Set up command-line access" and "Create the pipelines" are finished).
# Prerequisites it assumes: you are signed in to Azure and Azure DevOps with the
# CLI, and both pipelines exist as definitions.
#
#   export AZURE_DEVOPS_ORG="my-org"          # the name in https://dev.azure.com/<org>
#   export AZURE_DEVOPS_PROJECT="tour-of-heroes"
#   bash scripts/create-branch-policies.sh
#
# Design notes
#   * Every policy is attempted independently. A policy that fails (the CLI
#     extension occasionally renames a flag between versions) prints a warning
#     and the rest are still attempted, so one bad flag never aborts the run.
#   * Anything this script cannot set, it prints, so you can finish in the web
#     UI. The script therefore ALWAYS ends with a checklist to compare against.
#   * Safe to re-run: Azure DevOps rejects an exact duplicate policy, which this
#     script reports as "already exists" and carries on.
# =============================================================================

# Deliberately NOT `set -e`: see the design note above.
set -uo pipefail

ORG="${AZURE_DEVOPS_ORG:-}"
PROJECT="${AZURE_DEVOPS_PROJECT:-tour-of-heroes}"
# The repository name as it appears in Azure DevOps.
REPOSITORY="${AZURE_DEVOPS_REPO:-angular-tour-of-heroes}"
# The branch to protect. Azure DevOps wants the fully qualified ref name.
BRANCH_REF="${PROTECTED_BRANCH_REF:-refs/heads/main}"
# The pull-request pipeline exactly as you named it in readme.md step 8.
# (If you used a different name, override this or find the real name with:
#  az pipelines list --org ... --project ... )
PR_PIPELINE_NAME="${PR_PIPELINE_NAME:-PR Validation}"
# Path filter "/" means "the whole repository" (supported on the build policy).
PATH_FILTER="/"

if [ -z "$ORG" ]; then
  echo "ERROR: set AZURE_DEVOPS_ORG first, e.g." >&2
  echo "         export AZURE_DEVOPS_ORG=\"my-org\"" >&2
  echo "       (that is the '<org>' part of https://dev.azure.com/<org>)" >&2
  exit 1
fi

ORG_URL="https://dev.azure.com/${ORG}"

if ! command -v az >/dev/null 2>&1; then
  echo "ERROR: the Azure CLI ('az') is not installed. See readme.md step 1." >&2
  exit 1
fi

if ! az extension list --query "[?name=='azure-devops'] | [0].name" -o tsv 2>/dev/null | grep -q azure-devops; then
  echo "ERROR: the azure-devops CLI extension is missing. Run:  az extension add --name azure-devops" >&2
  exit 1
fi

echo "==> Target: $ORG_URL / $PROJECT / $REPOSITORY, protecting $BRANCH_REF"
if ! az devops project show --project "$PROJECT" --org "$ORG_URL" --query id -o tsv >/dev/null 2>&1; then
  echo "ERROR: project '$PROJECT' was not found in '$ORG'." >&2
  echo "       Check the org name and that you are authenticated (readme.md steps 2-4)." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Resolve ids the policy commands need.
# ---------------------------------------------------------------------------
echo "==> Looking up the repository id"
REPO_ID="$(az repos show --repository "$REPOSITORY" --org "$ORG_URL" --project "$PROJECT" --query id -o tsv 2>/dev/null || true)"
if [ -z "$REPO_ID" ]; then
  echo "ERROR: repository '$REPOSITORY' not found in project '$PROJECT'." >&2
  echo "       List what is there with:  az repos list --org $ORG_URL --project $PROJECT" >&2
  exit 1
fi
echo "    repository id: $REPO_ID"

echo "==> Looking up the pull-request pipeline definition id"
PR_DEF_ID="$(az pipelines list --name "$PR_PIPELINE_NAME" --org "$ORG_URL" --project "$PROJECT" --query "[0].id" -o tsv 2>/dev/null || true)"
if [ -z "$PR_DEF_ID" ]; then
  echo "WARNING: could not find a pipeline named '$PR_PIPELINE_NAME'." >&2
  echo "         The build-validation policy needs its definition id; set the" >&2
  echo "         remaining policies below in the web UI." >&2
  echo "         Available pipelines:  az pipelines list --org $ORG_URL --project $PROJECT" >&2
fi

# ---------------------------------------------------------------------------
# Helper: run one policy command; never abort the whole script.
# ---------------------------------------------------------------------------
attempt() {
  local label="$1"
  shift
  echo ""
  echo "==> $label"
  echo "    \$ $*"
  local out
  if out="$("$@" 2>&1)"; then
    echo "    OK"
  else
    if printf '%s' "$out" | grep -qi 'already exists\|TF401025\|VS403540'; then
      echo "    OK (policy already exists)"
    else
      echo "    WARNING: not applied. Set it in the web UI instead" >&2
      echo "    (Repos > $REPOSITORY > Branches > main > Branch policies)." >&2
      printf '%s\n' "$out" | sed 's/^/      | /' >&2
      echo "    If the flag names differ on your extension version, run:" >&2
      echo "      az repos policy --help" >&2
    fi
  fi
}

# ---------------------------------------------------------------------------
# 1. Build validation - the important one. Requires the PR pipeline id.
#    (azure-devops CLI extension 1.0.12 calls this `policy build`; older docs
#    show `policy build-validation`. Check `az repos policy --help`.)
# ---------------------------------------------------------------------------
if [ -n "${PR_DEF_ID:-}" ]; then
  attempt "Require the PR Validation pipeline to succeed before merge" \
    az repos policy build create \
      --build-definition-id "$PR_DEF_ID" \
      --display-name "$PR_PIPELINE_NAME" \
      --enabled true \
      --blocking true \
      --manual-queue-only false \
      --queue-on-source-update-only false \
      --valid-duration 0 \
      --branch "$BRANCH_REF" \
      --repository-id "$REPO_ID" \
      --path-filter "$PATH_FILTER" \
      --org "$ORG_URL" \
      --project "$PROJECT"
fi

# 2. At least one reviewer, and a fresh commit must be re-approved.
attempt "Require 1 reviewer to approve" \
  az repos policy approver-count create \
    --minimum-approver-count 1 \
    --enabled true \
    --blocking true \
    --allow-downvotes true \
    --creator-vote-counts false \
    --reset-on-source-push true \
    --branch "$BRANCH_REF" \
    --repository-id "$REPO_ID" \
    --org "$ORG_URL" \
    --project "$PROJECT"

# 3. Every comment must be resolved.
attempt "Require all comments to be resolved" \
  az repos policy comment-required create \
    --enabled true \
    --blocking true \
    --branch "$BRANCH_REF" \
    --repository-id "$REPO_ID" \
    --org "$ORG_URL" \
    --project "$PROJECT"

# 4. Every pull request must link a work item.
attempt "Require a linked work item" \
  az repos policy work-item-linking create \
    --enabled true \
    --blocking true \
    --branch "$BRANCH_REF" \
    --repository-id "$REPO_ID" \
    --org "$ORG_URL" \
    --project "$PROJECT"

# 5. Squash-merge only, so `main` stays one commit per pull request.
attempt "Force squash merges only" \
  az repos policy merge-strategy create \
    --enabled true \
    --blocking true \
    --allow-squash true \
    --allow-no-fast-forward false \
    --allow-rebase false \
    --allow-rebase-merge false \
    --branch "$BRANCH_REF" \
    --repository-id "$REPO_ID" \
    --org "$ORG_URL" \
    --project "$PROJECT"

# ---------------------------------------------------------------------------
# What is set now, and what is left for the browser.
# ---------------------------------------------------------------------------
echo ""
echo "========================================================================="
echo " Policies now on $BRANCH_REF"
echo "========================================================================="
az repos policy list --branch "$BRANCH_REF" --repository-id "$REPO_ID" --org "$ORG_URL" --project "$PROJECT" \
  --query "[].{Policy:type.displayName, Blocking:isBlocking, Enabled:isEnabled}" --output table 2>/dev/null \
  || echo "(could not list policies - check them in the web UI)"

cat <<'CHECKLIST'

Manual checklist
----------------
Compare the list above against this and set anything missing in
Repos > <repo> > Branches > main > Branch policies:

  [ ] Build validation      : PR Validation pipeline, "Required" = On
  [ ] Reviewers             : minimum number of reviewers = 1,
                              "Reset all votes" / "Reset reviewer votes when new
                              changes are pushed" = On
  [ ] Comment resolution    : On
  [ ] Work items linked     : On
  [ ] Merge strategy        : Squash merge only (others Off)
  [ ] Restrict push to users: Administrators (or a named list) only, for main
  [ ] Path filters          : "/" covers the whole repository

Then confirm it works: create a throwaway branch, push a change that breaks a
unit test, open a pull request, and check the "PR Validation" check appears and
fails, and that merge is blocked.
CHECKLIST
