#!/usr/bin/env bash
# =============================================================================
# scripts/deploy-infra.sh
#
# Creates (or updates) the Azure resources that the pipeline deploys INTO:
# resource group + registry + Container Apps environment + dev/prod apps.
#
# Run it from the ROOT of your cloned repository:
#
#   bash scripts/deploy-infra.sh
#
# You need: the Azure CLI, logged in (az login), and permission to create a
# resource group, a registry and Container Apps in your subscription.
#
# It is idempotent - run it again after changing anything in infra/main.bicep.
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# What to create. Override any of these by exporting them first, e.g.
#   LOCATION=australiasoutheast RESOURCE_GROUP=rg-mine bash scripts/deploy-infra.sh
# ---------------------------------------------------------------------------
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-frontier-tour-of-heroes}"
LOCATION="${LOCATION:-australiaeast}"
# Set USE_PARAMS_FILE=0 to deploy with main.bicep's built-in defaults instead
# of infra/params.dev.json. Either way the values are the same today.
USE_PARAMS_FILE="${USE_PARAMS_FILE:-1}"

BICEP_FILE="infra/main.bicep"
PARAMS_FILE="infra/params.dev.json"

# ---------------------------------------------------------------------------
# Preflight - fail here rather than halfway through a deployment
# ---------------------------------------------------------------------------
if ! command -v az >/dev/null 2>&1; then
  echo "ERROR: the Azure CLI ('az') is not installed or not on PATH." >&2
  echo "       See readme.md, step 1." >&2
  exit 1
fi

if [ ! -f "$BICEP_FILE" ]; then
  echo "ERROR: $BICEP_FILE not found. Run this from the repository root." >&2
  echo "       (pwd is: $(pwd))" >&2
  exit 1
fi

echo "==> Checking you are logged in to the Azure CLI"
# 'az account show' fails when not logged in, or when no subscription is set.
if ! az account show --output table 2>/dev/null; then
  echo ""
  echo "Not logged in (or no subscription selected). Run:" >&2
  echo "    az login" >&2
  echo "    az account set --subscription \"<your subscription name>\"" >&2
  exit 1
fi

echo ""
echo "==> About to create or update, in subscription shown above:"
echo "    resource group : $RESOURCE_GROUP ($LOCATION)"
echo "    template       : $BICEP_FILE"
if [ "$USE_PARAMS_FILE" = "1" ] && [ -f "$PARAMS_FILE" ]; then
  echo "    parameters     : $PARAMS_FILE"
else
  echo "    parameters     : (template defaults)"
fi
echo ""

# ---------------------------------------------------------------------------
# Optional preview. Uncomment the next line to see what would change without
# changing anything. It is not perfect for preview-only resources, but it is
# good enough to catch a wrong subscription or a name collision.
# ---------------------------------------------------------------------------
# az deployment group what-if --resource-group "$RESOURCE_GROUP" --template-file "$BICEP_FILE"

# ---------------------------------------------------------------------------
# 1. Resource group. 'create' is a no-op-ish success if it already exists as
#    long as the region matches, so we tolerate a failure here and keep going.
# ---------------------------------------------------------------------------
echo "==> Ensuring resource group '$RESOURCE_GROUP' exists in '$LOCATION'"
if ! az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --output table; then
  echo "WARNING: could not create the resource group. If it already exists in" >&2
  echo "         another region that is the reason - the deployment will still" >&2
  echo "         be attempted against the existing one." >&2
fi

# ---------------------------------------------------------------------------
# 2. The deployment itself. --no-wait is intentionally NOT used: waiting keeps
#    the printed outputs together so you can copy them into your notes.
#    (If Container Apps provisioning outlives ARM's write timeout this can
#    report failure for work Azure completes anyway - the error handler below
#    says how to tell the difference.)
# ---------------------------------------------------------------------------
echo ""
echo "==> Deploying infra/main.bicep (this takes several minutes)"
if [ "$USE_PARAMS_FILE" = "1" ] && [ -f "$PARAMS_FILE" ]; then
  DEPLOY_CMD=(az deployment group create
    --resource-group "$RESOURCE_GROUP"
    --template-file "$BICEP_FILE"
    --parameters "@$PARAMS_FILE"
    --output json)
else
  DEPLOY_CMD=(az deployment group create
    --resource-group "$RESOURCE_GROUP"
    --template-file "$BICEP_FILE"
    --output json)
fi

if ! "${DEPLOY_CMD[@]}"; then
  echo "==> Deployment reported failure. BEFORE re-running, check what Azure" >&2
  echo "    actually finished - ARM can time out on Container Apps while the" >&2
  echo "    provider completes the work moments later:" >&2
  echo "      az resource list -g $RESOURCE_GROUP -o table" >&2
  echo "    Six resources 'Succeeded' but an app URL 404s? Delete that one app" >&2
  echo "    (az containerapp delete -n <app> --yes) and re-run this script -" >&2
  echo "    see readme.md Troubleshooting, 'Operation expired'." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# 3. Print just the outputs so they are easy to write down. ARM's query plane
#    is eventually consistent: immediately after a blocking create returns,
#    the outputs can briefly read as null - so retry, and print JSON (a table
#    formatter renders nested {type,value} objects as blank cells).
# ---------------------------------------------------------------------------
echo ""
echo "==> Outputs (write these down - readme.md step 7 needs devUrl/prodUrl)"
outputs="null"
for attempt in 1 2 3 4 5; do
  outputs="$(az deployment group show \
    --resource-group "$RESOURCE_GROUP" \
    --name main \
    --query "properties.outputs" \
    --output json 2>/dev/null || echo null)"
  [ "$outputs" != "null" ] && [ -n "$outputs" ] && break
  echo "    (outputs not visible yet, retry $attempt/5 in 5s...)" >&2
  sleep 5
done
echo "$outputs"

cat <<'NEXT'

Next steps
----------
1. Confirm the Azure DevOps service connection (readme.md step 5.4) shares the
   subscription these resources live in, and that ci/variables/common.yml names
   match the outputs above.
2. Grant the pipeline's identity AcrPush on the registry - only possible NOW
   that the registry exists (readme.md step 5.4, "Also give the pipeline
   permission to push images").
3. Record devUrl/prodUrl (readme.md step 7), then push the app repo and create
   the pipelines (readme.md steps 5.2-5.3 and 8).
NEXT
