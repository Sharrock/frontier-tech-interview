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
#
# NB: no port handling here ON PURPOSE. A Container App's ingress targetPort
# is fixed when the app is created (az containerapp update has no port flag),
# so infra/main.bicep seeds the app with an image that listens on the same
# 8080 as the real app. If your app ever changes port, the app resource has
# to be deleted and recreated from the template.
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

# Snapshot the revision names BEFORE the update. In this API version a revision
# does not report which image it runs, so "which revision did I just create?" is
# answered by "whichever name is new". That matters: the previous (seed) revision
# keeps reporting Healthy+Running for a while, so a check that accepts *any*
# healthy revision declares a broken deploy successful.
BEFORE_REVISIONS="$(az containerapp revision list \
    --name "$CONTAINER_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --query '[].name' -o tsv 2>/dev/null | tr -d '\r' || true)"

echo "==> az containerapp update"
# --only-show-errors keeps the JSON noise out of the logs; failures still pass
# their exit code through to the task. Only the image changes - the ingress
# targetPort is immutable and the Bicep seed already pinned it to 8080, the
# port this image listens on.
az containerapp update \
    --name "$CONTAINER_APP_NAME" \
    --resource-group "$RESOURCE_GROUP" \
    --image "$IMAGE_URI" \
    --only-show-errors \
    || fail "az containerapp update failed. Common causes: the container app does not exist yet (run infra/main.bicep, see readme.md step 6), the managed environment is still provisioning, or the identity lacks AcrPull on the registry."

# ---------------------------------------------------------------------------
# Wait for the platform to bring the new revision up.
#
# Which fields are polled, and why they are the ones to trust:
#   properties.provisioningState  the ARM resource state. It reads 'Succeeded'
#                                 as soon as Azure has ACCEPTED the update, so
#                                 it says nothing about the container starting.
#   properties.healthState        Healthy | Unhealthy | None
#   properties.runningState       Running | ActivationFailed | Failed | ...
#   Do NOT poll properties.ready: it existed in older revision payloads and is
#   absent from the current one, so a '[properties.ready]' query comes back
#   blank and a loop waiting for 'True' times out even on a healthy app.
# ---------------------------------------------------------------------------
revision_state() {
    az containerapp revision list \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query '[].[name, properties.healthState, properties.runningState]' -o tsv 2>/dev/null \
        | tr -d '\r' || true
}

# Once the platform has given up on a revision it does not recover on its own,
# so there is nothing to gain from spending the remaining timeout on it. A
# revision can pass through Unhealthy while starting, so this list is limited
# to states that are terminal, and a state must repeat across two polls before
# the script acts on it.
is_fatal_running_state() {
    case "$1" in
        ActivationFailed|Failed|Timeout|ImagePullBackOff|ErrImagePull|CrashLoopBackOff) return 0 ;;
        *) return 1 ;;
    esac
}

# The replica list is where the container's own failure reason lives
# (CrashLoopBackOff, ImagePullBackOff, ...), which the revision level hides.
dump_replica_diagnostics() {
    revision="${1:-}"
    if [ -z "$revision" ] || [ "$revision" = "None" ]; then
        # JMESPath has no negative index, so take the last line in bash.
        revision="$(az containerapp revision list \
            --name "$CONTAINER_APP_NAME" \
            --resource-group "$RESOURCE_GROUP" \
            --query '[].name' -o tsv 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
    fi
    [ -n "$revision" ] && [ "$revision" != "None" ] || return 0
    echo "==> replica diagnostics for $revision"
    az containerapp replica list \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --revision "$revision" \
        --query '[].properties.containers[].{container:name, ready:ready, restarts:restartCount, state:runningStateDetails}' \
        -o table 2>/dev/null | sed 's/^/    /' || true
    return 0
}

DEADLINE=$(( $(date +%s) + WAIT_SECONDS ))
attempt=0
provisioning="Unknown"
failed_streak=0

while [ "$(date +%s)" -lt "$DEADLINE" ]; do
    attempt=$(( attempt + 1 ))
    sleep 10

    provisioning="$(az containerapp show \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query 'properties.provisioningState' -o tsv 2>/dev/null || echo Unknown)"

    case "$provisioning" in
        Failed|Canceled|Deleted)
            az containerapp show --name "$CONTAINER_APP_NAME" --resource-group "$RESOURCE_GROUP" -o json >&2 || true
            fail "container app provisioning ended in state '$provisioning'"
            ;;
    esac

    states="$(revision_state)"

    # The revision this run created = the first name that was not there before
    # the update.
    new_revision="$(printf '%s\n' "$states" \
        | cut -f1 \
        | while read -r name; do
              [ -n "$name" ] || continue
              printf '%s\n' "$BEFORE_REVISIONS" | grep -qxF "$name" || printf '%s\n' "$name"
          done \
        | tail -n 1 || true)"

    new_health=""
    new_running=""
    healthy=0
    if [ -n "$new_revision" ]; then
        new_line="$(printf '%s\n' "$states" | awk -F'\t' -v n="$new_revision" '$1 == n' | head -n 1 || true)"
        new_health="$(printf '%s' "$new_line" | cut -f2)"
        new_running="$(printf '%s' "$new_line" | cut -f3)"
    else
        # No new revision. Either the platform has not created it yet, or this
        # deploy was a no-op because the app already ran this image - in which
        # case an existing healthy revision is the right answer.
        healthy="$(printf '%s\n' "$states" | awk -F'\t' '$2 == "Healthy" && $3 == "Running"' | grep -c . || true)"
    fi

    echo "    poll $attempt: provisioningState=$provisioning newRevision=${new_revision:-none} state=${new_health:-?}/${new_running:-?} healthyRevisions=$healthy"

    if [ -n "$new_revision" ]; then
        if [ "$new_health" = "Healthy" ] && [ "$new_running" = "Running" ]; then
            echo "==> Revision $new_revision is running and healthy."
            printf '%s\n' "$states" | sed 's/^/    /'
            exit 0
        fi
        if is_fatal_running_state "$new_running"; then
            failed_streak=$(( failed_streak + 1 ))
        else
            failed_streak=0
        fi
        if [ "$failed_streak" -ge 2 ]; then
            echo "==> Revision $new_revision is $new_running - the platform has given up on it."
            dump_replica_diagnostics "$new_revision"
            fail "revision $new_revision ended in runningState=$new_running: the container itself never started (see the replica state above). Usual causes: the process exits immediately - for nginx that is a config error, reproduce it locally with 'docker run --rm -v \"\$PWD/docker/nginx.conf:/etc/nginx/conf.d/default.conf:ro\" <base-image> nginx -t'; the image listens on a port other than the app's immutable ingress targetPort (infra/main.bicep seedTargetPort vs docker/nginx.conf 'listen'); or the image cannot be pulled (AcrPull for the app's identity)."
        fi
    elif [ "${healthy:-0}" -ge 1 ] && [ "$CURRENT_IMAGE" = "$IMAGE_URI" ]; then
        echo "==> No new revision: the app already ran this image, and a revision is Healthy+Running."
        printf '%s\n' "$states" | sed 's/^/    /'
        exit 0
    fi
done

printf '%s\n' "$(revision_state)" | sed 's/^/    /'

if [ "$FAIL_ON_NO_REVISION" = "true" ] || [ "$FAIL_ON_NO_REVISION" = "1" ]; then
    dump_replica_diagnostics "${new_revision:-}"
    fail "no revision reported Healthy+Running within ${WAIT_SECONDS}s (last provisioningState=$provisioning, newRevision=${new_revision:-none}). The HTTP check in the verify stage may still have useful detail."
fi
warn "no revision reported Healthy+Running within ${WAIT_SECONDS}s (last provisioningState=$provisioning); continuing because FAIL_ON_NO_REVISION=$FAIL_ON_NO_REVISION"
