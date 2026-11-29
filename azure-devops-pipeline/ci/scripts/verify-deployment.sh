#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# ci/scripts/verify-deployment.sh
#
# Mandatory requirement: verify the application is running after deployment.
#
# Three checks, in increasing strength:
#   1. the container app itself reports a healthy/running state (via az),
#   2. its HTTP health endpoint (/healthz) answers 200,
#   3. the served page really is the application (marker in the HTML) AND
#      reports the version we just deployed (/build-info.txt written by the
#      Dockerfile) - so a stale or wrong build cannot pass as "running".
#
# Runs inside an AzureCLI@2 task (already logged in), so the FQDN can be looked
# up instead of hard-coded. Set PROBE_URL to skip the lookup (useful for a
# private environment or a local run).
#
# Required environment variables:
#   CONTAINER_APP_NAME   or PROBE_URL (one of the two)
# Optional:
#   RESOURCE_GROUP       needed for the az lookups
#   PROBE_URL            e.g. https://app-tour-of-heroes-dev.australiaeast.azurecontainerapps.io
#   EXPECTED_VERSION     the image tag that was deployed, e.g. 1.0.42
#   HEALTH_PATH          default /healthz
#   APP_PATH             default /
#   BUILD_INFO_PATH      default /build-info.txt
#   MARKER               regex the page must contain, default 'my-root|app-root'
#                        (this fork's root component is <my-root>)
#   MAX_WAIT_SECONDS     total time to keep probing, default 180
#   RETRY_DELAY          seconds between probes, default 10
#   RequireBuildInfo     'true' to fail when /build-info.txt is missing/mismatched
#                        (default true)
# ---------------------------------------------------------------------------
set -eu

fail() { echo "##[error] $*" >&2; exit 1; }
warn() { echo "##[warning] $*"; }
step() { echo; echo "=== $*"; }

: "${CONTAINER_APP_NAME:=}"
RESOURCE_GROUP="${RESOURCE_GROUP:-}"
PROBE_URL="${PROBE_URL:-}"
EXPECTED_VERSION="${EXPECTED_VERSION:-}"
HEALTH_PATH="${HEALTH_PATH:-/healthz}"
APP_PATH="${APP_PATH:-/}"
BUILD_INFO_PATH="${BUILD_INFO_PATH:-/build-info.txt}"
MARKER="${MARKER:-my-root|app-root}"
MAX_WAIT_SECONDS="${MAX_WAIT_SECONDS:-180}"
RETRY_DELAY="${RETRY_DELAY:-10}"
REQUIRE_BUILD_INFO="$(printf '%s' "${RequireBuildInfo:-true}" | tr '[:upper:]' '[:lower:]')"

command -v curl >/dev/null 2>&1 || fail "curl is not installed on this agent."

if [ -z "$PROBE_URL" ] && [ -z "$CONTAINER_APP_NAME" ]; then
    fail "Set CONTAINER_APP_NAME (to look the URL up with az) or PROBE_URL (to probe a fixed URL)."
fi

# --- helper: HTTP GET, echoes the status code, body saved to $2 -------------
http_get() {
    local url="$1" body_file="$2" status
    status="$(curl --silent --show-error --location \
        --max-time 30 --output "$body_file" --write-out '%{http_code}' "$url" 2>/dev/null || echo 000)"
    printf '%s' "$status"
}

# ---------------------------------------------------------------------------
step "0. Resolve endpoint"
# ---------------------------------------------------------------------------
if [ -n "$PROBE_URL" ]; then
    BASE_URL="${PROBE_URL%/}"
    echo "==> Using PROBE_URL: $BASE_URL"
else
    command -v az >/dev/null 2>&1 || fail "az not found; set PROBE_URL to probe without az."
    [ -n "$RESOURCE_GROUP" ] || fail "RESOURCE_GROUP is required when CONTAINER_APP_NAME is used."
    FQDN="$(az containerapp show \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query 'properties.configuration.ingress.fqdn' -o tsv 2>/dev/null || true)"
    [ -n "$FQDN" ] && [ "$FQDN" != "None" ] \
        || fail "Could not read properties.configuration.ingress.fqdn from container app '$CONTAINER_APP_NAME'. Is ingress enabled (infra/main.bicep) and is the name correct?"
    BASE_URL="https://$FQDN"
    echo "==> Container app FQDN: $BASE_URL"
fi

# ---------------------------------------------------------------------------
step "1. Azure-side state of the container app"
# ---------------------------------------------------------------------------
if command -v az >/dev/null 2>&1 && [ -n "$CONTAINER_APP_NAME" ] && [ -n "$RESOURCE_GROUP" ]; then
    az containerapp show \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query '{name:name, provision:properties.provisioningState, image:properties.template.containers[0].image, ingress:properties.configuration.ingress.external}' \
        -o json || warn "az containerapp show failed; continuing with the HTTP checks"

    az containerapp revision list \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --query '[].[name, properties.active, properties.ready]' -o table 2>/dev/null \
        || warn "could not list revisions"
else
    warn "skipping az-based state check (no CONTAINER_APP_NAME/RESOURCE_GROUP or no az); relying on HTTP checks only"
fi

# ---------------------------------------------------------------------------
step "2. HTTP health check: $BASE_URL$HEALTH_PATH"
# ---------------------------------------------------------------------------
DEADLINE=$(( $(date +%s) + MAX_WAIT_SECONDS ))
attempt=0
health_status="000"
until [ "$(date +%s)" -ge "$DEADLINE" ]; do
    attempt=$(( attempt + 1 ))
    health_status="$(http_get "$BASE_URL$HEALTH_PATH" /tmp/healthz.txt)"
    echo "    probe $attempt: HTTP $health_status  ($(cat /tmp/healthz.txt 2>/dev/null | head -n 1))"
    if [ "$health_status" = "200" ]; then
        break
    fi
    sleep "$RETRY_DELAY"
done

if [ "$health_status" != "200" ]; then
    echo "---- last response (if any) ----"
    head -n 20 /tmp/healthz.txt 2>/dev/null || true
    echo "--------------------------------"
    echo "Hint: browse to $BASE_URL$HEALTH_PATH, and check the Container App's"
    echo "      Log stream (portal: Container App -> Monitoring -> Log stream) for"
    echo "      container start errors such as a port mismatch with targetPort 8080."
    fail "health endpoint never returned 200 (last status $health_status) after ${MAX_WAIT_SECONDS}s"
fi
echo "==> Health endpoint is healthy."

# ---------------------------------------------------------------------------
step "3. The served page is the application"
# ---------------------------------------------------------------------------
app_status="$(http_get "$BASE_URL$APP_PATH" /tmp/index.html)"
echo "==> GET $BASE_URL$APP_PATH -> HTTP $app_status"
if [ "$app_status" != "200" ]; then
    fail "application root returned HTTP $app_status"
fi
if grep -qiE "$MARKER" /tmp/index.html; then
    echo "==> Found expected marker '/$MARKER/' in the served HTML."
    grep -oiE '<title>[^<]*</title>|<(my-root|app-root)[^>]*>' /tmp/index.html | head -n 3 || true
else
    echo "---- first 20 lines of served HTML ----"
    head -n 20 /tmp/index.html || true
    echo "---------------------------------------"
    fail "served HTML did not contain the expected marker '$MARKER' - something else is answering at this URL"
fi

# ---------------------------------------------------------------------------
step "4. The running build is the version we deployed"
# ---------------------------------------------------------------------------
BUILD_INFO_STATUS="000"
if [ -n "$EXPECTED_VERSION" ]; then
    BUILD_INFO_STATUS="$(http_get "$BASE_URL$BUILD_INFO_PATH" /tmp/build-info.txt)"
    echo "==> GET $BUILD_INFO_PATH -> HTTP $BUILD_INFO_STATUS"
    cat /tmp/build-info.txt 2>/dev/null || true

    if [ "$BUILD_INFO_STATUS" != "200" ]; then
        if [ "$REQUIRE_BUILD_INFO" = "true" ] || [ "$REQUIRE_BUILD_INFO" = "1" ]; then
            fail "$BUILD_INFO_PATH returned HTTP $BUILD_INFO_STATUS, so the deployed version cannot be confirmed. The Dockerfile writes it into the bundle; if you removed it, set RequireBuildInfo=false."
        fi
        warn "$BUILD_INFO_PATH unavailable - cannot confirm the running version (RequireBuildInfo=$REQUIRE_BUILD_INFO)"
    else
        RUNNING_VERSION="$(sed -n 's/^version=//p' /tmp/build-info.txt 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
        RUNNING_COMMIT="$(sed -n 's/^commit=//p' /tmp/build-info.txt 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
        echo "==> Expected version : $EXPECTED_VERSION"
        echo "==> Reported version : ${RUNNING_VERSION:-<none>}"
        echo "==> Reported commit  : ${RUNNING_COMMIT:-<none>}"
        if [ "$RUNNING_VERSION" != "$EXPECTED_VERSION" ]; then
            fail "the live app reports version '${RUNNING_VERSION:-<none>}' but the pipeline deployed '$EXPECTED_VERSION'. The rollout has not taken effect (or the image's build args were not passed)."
        fi
        echo "==> Version match confirmed."
    fi
else
    warn "EXPECTED_VERSION was not supplied, so only liveness (not version) was verified."
fi

echo
echo "DEPLOYMENT VERIFICATION PASSED"
echo "  endpoint : $BASE_URL"
echo "  health   : HTTP $health_status on $HEALTH_PATH"
echo "  app      : HTTP $app_status on $APP_PATH (marker '$MARKER' present)"
echo "  version  : ${EXPECTED_VERSION:-not checked} (build-info HTTP $BUILD_INFO_STATUS)"
