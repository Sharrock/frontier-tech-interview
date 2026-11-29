#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Builds the Angular application image and pushes it to Azure Container
# Registry with an immutable, versioned tag.
#
# Called from ci/templates/job-container-image.yml inside an AzureCLI@2 task,
# which has already logged in with the Azure Resource Manager service
# connection (so `az` commands are authenticated).
#
# Required environment variables (all set by the pipeline):
#   ACR_NAME        e.g. frontieracrdev01
#   ACR_REPOSITORY  e.g. tour-of-heroes
#   IMAGE_TAG       e.g. 1.0.42   (major.minor.buildId)
#   DOCKERFILE      e.g. docker/Dockerfile
#   BUILD_CONTEXT   e.g. .        (the repository root)
# Optional:
#   GIT_COMMIT      written into the image as a label for traceability
#   PUBLISH_LATEST  "true" to additionally push the ':latest' tag
# ---------------------------------------------------------------------------
set -euo pipefail

fail() { echo "##[error]$*" >&2; exit 1; }

: "${ACR_NAME:?ACR_NAME is not set}"
: "${ACR_REPOSITORY:?ACR_REPOSITORY is not set}"
: "${IMAGE_TAG:?IMAGE_TAG is not set}"
DOCKERFILE="${DOCKERFILE:-docker/Dockerfile}"
BUILD_CONTEXT="${BUILD_CONTEXT:-.}"
GIT_COMMIT="${GIT_COMMIT:-unknown}"
PUBLISH_LATEST="$(printf '%s' "${PUBLISH_LATEST:-false}" | tr '[:upper:]' '[:lower:]')"

command -v docker >/dev/null 2>&1 || fail "docker is not available on this agent."
command -v az     >/dev/null 2>&1 || fail "the Azure CLI is not available on this agent."

STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo "==> Registry"
LOGIN_SERVER="$(az acr show --name "$ACR_NAME" --query loginServer --output tsv)" \
  || fail "Could not read ACR '$ACR_NAME'. Check the name and that the service connection's service principal can read it."
echo "    login server : $LOGIN_SERVER"

# `az acr login` exchanges the current Azure identity for a short-lived docker
# credential. It works for a service principal too, so the registry admin user
# can stay disabled.
echo "==> az acr login '$ACR_NAME'"
az acr login --name "$ACR_NAME" \
  || fail "az acr login failed. The service principal needs the 'AcrPush' role on the registry (see readme.md, step 5)."

IMAGE="${LOGIN_SERVER}/${ACR_REPOSITORY}:${IMAGE_TAG}"
echo "==> Building $IMAGE"
echo "    dockerfile   : $DOCKERFILE"
echo "    build context: $BUILD_CONTEXT"
docker build \
  --file "$DOCKERFILE" \
  --build-arg "GIT_COMMIT=${GIT_COMMIT}" \
  --build-arg "IMAGE_VERSION=${IMAGE_TAG}" \
  --label "org.opencontainers.image.revision=${GIT_COMMIT}" \
  --label "org.opencontainers.image.version=${IMAGE_TAG}" \
  --label "org.opencontainers.image.created=${STARTED_AT}" \
  --tag "$IMAGE" \
  "$BUILD_CONTEXT"

if [ "$PUBLISH_LATEST" = "true" ]; then
  LATEST="${LOGIN_SERVER}/${ACR_REPOSITORY}:latest"
  docker tag "$IMAGE" "$LATEST"
  echo "==> Also tagging $LATEST"
fi

echo "==> Pushing"
docker push "$IMAGE"
if [ "$PUBLISH_LATEST" = "true" ]; then
  docker push "${LOGIN_SERVER}/${ACR_REPOSITORY}:latest"
fi

echo "==> Published digests"
az acr repository show-tags \
  --name "$ACR_NAME" \
  --repository "$ACR_REPOSITORY" \
  --output table || echo "(could not list ACR tags - not fatal)"

DIGEST="$(docker inspect --format='{{index .RepoDigests 0}}' "$IMAGE" 2>/dev/null || echo 'n/a')"
echo "    pushed image : $IMAGE"
echo "    digest       : $DIGEST"

# Publish the image reference as a job output variable so later stages can use it.
echo "##vso[task.setvariable variable=imageUri;isOutput=true]${IMAGE}"
echo "##vso[task.setvariable variable=imageDigest;isOutput=true]${DIGEST}"

echo "==> Done."
