# Jellystat all-in-one: upstream Jellystat image + bundled PostgreSQL.
# Intended for single-container deployments (e.g. Unraid) where running a
# separate Postgres container is unwanted.
FROM cyfershepard/jellystat:latest

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends postgresql-15 \
    # Drop the default cluster apt creates; the entrypoint manages its own
    # data directory so it can live on a bind-mounted volume.
    && pg_dropcluster 15 main \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

ENV PGDATA=/var/lib/postgresql/data \
    PG_BIN=/usr/lib/postgresql/15/bin \
    POSTGRES_USER=postgres \
    POSTGRES_DB=jfstat \
    POSTGRES_IP=127.0.0.1 \
    POSTGRES_PORT=5432

COPY aio-entrypoint.sh /aio-entrypoint.sh
RUN chmod +x /aio-entrypoint.sh

# Map this one directory to persist everything (PG data + generated secrets).
VOLUME /var/lib/postgresql

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD node -e "fetch('http://127.0.0.1:3000/auth/isconfigured').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

# Upstream ENTRYPOINT is docker-entrypoint.sh (node image); keep it and only
# swap the command so `node`/`npm` path handling stays identical.
CMD ["/aio-entrypoint.sh"]
