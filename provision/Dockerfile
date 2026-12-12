# Migration runner for one company database: migrations, seed and first-administrator provisioning in one image.
# Flyway 13.14.0 approved by the project owner on 2026-12-12 (docs/STACK.md). Change it only with a new approval.
#   docker build -f provision/Dockerfile -t axil-rep-db .
ARG FLYWAY_IMAGE=flyway/flyway:13.14.0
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
