# syntax=docker/dockerfile:1
# ---------------------------------------------------------------------------
# Multi-stage image for the Tour of Heroes Angular application.
#
#   stage 1 (build) : install dependencies and run `ng build --prod`
#   stage 2 (run)   : serve the static bundle with nginx (non-root)
#
# Build context MUST be the repository root (the pipeline passes `.`), e.g.
#   docker build --file docker/Dockerfile --tag tour-of-heroes:1.0.1 .
#
# ---- why Node 10 ------------------------------------------------------------
# This application is on Angular 6 (see package.json). The toolchain of that
# era (webpack 4 / node-sass 4.x) calls an OpenSSL hash function (md4) that was
# removed in OpenSSL 3, so builds on Node 17+ die with "error:0308010C
# digital envelope routines::unsupported" unless you jump through
# NODE_OPTIONS=--openssl-legacy-provider hoops. Node 10 also ships npm 6, which
# is the version the committed package-lock.json (lockfileVersion 1) was
# produced with.
#
# The pin is deliberately isolated to the two lines marked NODE VERSION below:
# when the app is upgraded to a modern Angular, change the base image there and
# nothing else in this file has to move.
# ---------------------------------------------------------------------------

# ---- NODE VERSION ------------------------------------------------------------
FROM node:10.24.1 AS build
WORKDIR /app

# Provenance passed in by the pipeline (ci/scripts/build-and-push-image.sh).
# They are declared here so `docker build --build-arg ...` does not warn.
ARG GIT_COMMIT=unknown
ARG IMAGE_VERSION=dev

# Install dependencies first so this layer is reused whenever only sources change.
COPY package.json package-lock.json ./
# `npm ci` is the reproducible install. It is only expected to fail if the
# lockfile drifts out of sync with package.json, so fall back (and let the
# developer see the warning) rather than failing the image build outright.
RUN (npm ci --no-audit --no-fund \
      && echo "==> installed with npm ci (lockfile honoured)") \
    || (echo "WARNING: npm ci failed; falling back to npm install. Reproduce locally with 'npm ci' and commit a fixed package-lock.json." \
      && rm -rf node_modules \
      && npm install --no-audit --no-fund)

# npm 6 does not understand --legacy-peer-deps, so none is passed anywhere.
COPY . .

# Production bundle. outputPath in angular.json is already "dist"; it is passed
# explicitly so the copy step below has one predictable location, and removed
# first so a stale bundle can never be baked into an image.
RUN rm -rf dist && npm run build -- --prod --output-path dist

# Record provenance next to the app. The deployment verification stage reads
# /build-info.txt from the live site and fails if the version does not match the
# tag that was just pushed - that answers "is the *expected* build running?",
# not just "is something answering?".
RUN printf 'version=%s\ncommit=%s\n' "$IMAGE_VERSION" "$GIT_COMMIT" > dist/build-info.txt \
    && cat dist/build-info.txt

# ---- stage 2: serve ---------------------------------------------------------
# nginxinc/nginx-unprivileged listens on an unprivileged port (8080) and runs as
# a non-root user, which is what Azure Container Apps expects.
FROM nginxinc/nginx-unprivileged:stable-alpine AS runtime

COPY docker/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html

# Validate the server config HERE, where a mistake costs seconds and fails the
# image build, instead of minutes later as CrashLoopBackOff / "Deployment
# Progress Deadline Exceeded" in Azure. nginx only parses conf.d at startup, so
# without this line a bad regex (see docker/nginx.conf) builds a "successful"
# image that can never start.
RUN nginx -t

EXPOSE 8080

# Container Apps uses its own health probes; this check is for `docker run`
# and local smoke testing. busybox wget is present in the alpine image.
HEALTHCHECK --interval=15s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1:8080/healthz | grep -q ok || exit 1
