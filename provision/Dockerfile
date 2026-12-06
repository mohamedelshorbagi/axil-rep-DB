# Migration runner for one company database: migrations, seed and first-administrator provisioning in one image.
# FLYWAY_IMAGE has no default on purpose: the Flyway version is pinned and approved separately (docs/STACK.md, "version pinned at scaffold").
#   docker build --build-arg FLYWAY_IMAGE=<approved flyway image tag> -f provision/Dockerfile -t axil-rep-db .
ARG FLYWAY_IMAGE
FROM ${FLYWAY_IMAGE}

USER root
# the psql client is needed for the provisioning step
RUN (apt-get update && apt-get install -y --no-install-recommends postgresql-client && rm -rf /var/lib/apt/lists/*) \
    || (apk add --no-cache postgresql-client)

WORKDIR /axil-rep-db
COPY flyway.conf ./flyway.conf
COPY migrations ./migrations
COPY seed ./seed
COPY provision ./provision
ENV AXIL_DB_ROOT=/axil-rep-db
ENTRYPOINT ["/axil-rep-db/provision/run.sh"]
