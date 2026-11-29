#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# ci/scripts/deploy-containerapp.sh
#
# Deploys an already-pushed, versioned container image to an Azure Container
# App and waits until Azure reports the update finished and a revision is
# ready. It is invoked from an AzureCLI@2 task, so `az` is already logged in
# with the pipeline's service connection.
#
# This script only *starts* the rollout and confirms Azure accepted it.
# ci/scripts/verify-deployment.sh is the one that proves the app answers HTTP.
#
# Required environment variables:
#   RESOURCE_GROUP        e.g. rg-frontier-tour-of-heroes
#   CONTAINER_APP_NAME    e.g. app-tour-of-heroes-dev
#   IMAGE_URI             full reference, e.g.
#                         frontieracrdev01.azurecr.io/tour-of-heroes:1.0.42
# Optional:
#   WAIT_SECONDS          how long to wait for the revision to become ready
#                         (default 300)
#   FAIL_ON_NO_REVISION   'true'/1 to fail if no revision reports ready
#                         (default true)
# ---------------------------------------------------------------------------
set -eu

fail() { echo "##[error] $*" >&2; exit 1; }
warn() { echo "##[warning] $*"; }

: "${RESOURCE_GROUP:?RESOURCE_GROUP must be set}"
: "${CONTAINER_APP_NAME:?CONTAINER_APP_NAME must be set}"
: "${IMAGE_URI:?IMAGE_URI must be set}"
WAIT_SECONDS="${WAIT_SECONDS:-300}"
FAIL_ON_NO_REVISION="$(printf '%s' "${FAIL_ON_NO_REVISION:-true}" | tr '[:upper:]' '[:lower:]')"

# Guard against an empty/unreplaced macro reaching az, which would otherwise
# produce a confusing "resource not found" far away from the real cause.
for pair in "RESOURCE_GROUP=$RESOURCE_GROUP" "CONTAINER_APP_NAME=$CONTAINER_APP_NAME" "IMAGE_URI=$IMAGE_URI"; do
    value="${pair#*=}"
    case "$value" in
        ''|'$'*|*'('*'')
            fail "$pair is empty or contains an unsubstituted pipeline macro. Check the stage variables in azure-pipelines.yml."
            ;;
    esac
done

command -v az >/dev/null 2>&1 || fail "Azure CLI (az) not found on PATH."

# `az containerapp` lives in an extension. On Microsoft-hosted agents it is
# installed automatically on first use; this makes the dependency explicit and
# gives a clear error instead of a stack trace if it cannot be installed.
if ! az containerapp --help >/dev/null 2>&1; then
    echo "==> installing the Azure CLI 'containerapp' extension"
    az extension add --name containerapp --upgrade >/dev/null 2>&1 \
        || az extension add --name containerapp >/dev/null 2>&1 \
        || warn "could not install the containerapp extension automatically; continuing in case it is bundled with this az version"
fi

echo "==> Azure CLI version : $(az version --query '[\"azure-cli\"]' -o tsv 2>/dev/null || echo unknown)"
echo "==> Resource group    : $RESOURCE_GROUP"
echo "==> Container app     : $CONTAINER_APP_NAME"
echo "==> Target image      : $IMAGE_URI"

CURRENT_IMAGE="$(az containerapp show \
    --name "$CONTAINER_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --query 'properties.template.containers[0].image' -o tsv 2>/dev/null || true)"
if [ -z "$CURRENT_IMAGE" ] || [ "$CURRENT_IMAGE" = "None" ]; then
    CURRENT_IMAGE="(unknown - first deployment?)"
fi
echo "==> Current image     : $CURRENT_IMAGE"

if [ "$CURRENT_IMAGE" = "$IMAGE_URI" ]; then
    echo "==> The app already runs this exact image; az update would be a no-op."
    echo "    (Container Apps reconciles by image reference, so re-deploying the same tag does not force a restart.)"
fi

echo "==> az containerapp update"
# --only-show-errors keeps the JSON noise out of the logs; failures still pass
# their exit code through to the task.
az containerapp update \
    --name "$CONTAINER_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --image "$IMAGE_URI" \
    --only-show-errors \
    || fail "az containerapp update failed. Common causes: the container app does not exist yet (run infra/main.bicep, see readme.md step 6), the managed environment is still provisioning, or the identity lacks AcrPull on the registry."

# ---------------------------------------------------------------------------
# Wait for Azure to finish reconciling, then look for a ready revision.
# ---------------------------------------------------------------------------
DEADLINE=$(( $(date +%s) + WAIT_SECONDS ))
attempt=0
provisioning="Unknown"
until [ "$(date +%s)" -ge "$DEADLINE" ]; do
    attempt=$(( attempt + 1 ))
    sleep 10

    provisioning="$(az containerapp show \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query 'properties.provisioningState' -o tsv 2>/dev/null || echo Unknown)"
    echo "    poll $attempt: provisioningState=$provisioning"

    case "$provisioning" in
        Failed|Canceled|Deleted)
            az containerapp show --name "$CONTAINER_APP_NAME" --resource-group "$RESOURCE_GROUP" -o json >&2 || true
            fail "container app provisioning ended in state '$provisioning'"
            ;;
        Succeeded)
            # Provisioning succeeded does not guarantee a healthy revision yet,
            # so require at least one active+ready revision before declaring done.
            ready="$(az containerapp revision list \
                --name "$CONTAINER_APP_NAME" \
                --resource-group "$RESOURCE_GROUP" \
                --query '[?properties.active].[properties.ready]' -o tsv 2>/dev/null | tr -d '\r' | grep -c 'True' || true)"
            echo "    poll $attempt: active revisions reporting ready = ${ready:-0}"
            if [ "${ready:-0}" -ge 1 ]; then
                echo "==> A revision is active and ready."
                az containerapp revision list \
                    --name "$CONTAINER_APP_NAME" \
                    --resource-group "$RESOURCE_GROUP" \
                    --query '[].[name, properties.active, properties.ready]' -o table || true
                exit 0
            fi
            ;;
    esac
done

az containerapp revision list \
    --name "$CONTAINER_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --query '[].[name, properties.active, properties.ready]' -o table || true

if [ "$FAIL_ON_NO_REVISION" = "true" ] || [ "$FAIL_ON_NO_REVISION" = "1" ]; then
    fail "no active revision reported ready within ${WAIT_SECONDS}s (last provisioningState=$provisioning). The HTTP check in the verify stage may still have useful detail."
fi
warn "no active revision reported ready within ${WAIT_SECONDS}s (last provisioningState=$provisioning); continuing because FAIL_ON_NO_REVISION=$FAIL_ON_NO_REVISION"
