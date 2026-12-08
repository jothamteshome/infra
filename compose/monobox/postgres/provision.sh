#!/bin/sh
# Creates or updates one app's Postgres role and database.
#
#   sh provision.sh <username> <database> <password>
#
# Safe to run on every deploy: role and database are only created when missing,
# password is reset to the current value each time
set -eu

if [ $# -eq 0 ] || [ $(($# % 3)) -ne 0 ]; then
    echo "ERROR: provision.sh needs a username, database and password for each app" >&2
    exit 1
fi

while [ $# -gt 0 ]; do
    USERNAME="$1"
    DATABASE="$2"
    PASSWORD="$3"
    shift 3

    # An empty value means an SSM read failed upstream; stop rather than blank a password
    if [ -z "$USERNAME" ] || [ -z "$DATABASE" ] || [ -z "$PASSWORD" ]; then
        echo "ERROR: missing username, database or password (database: '$DATABASE')" >&2
        exit 1
    fi

    # psql quotes each value itself (:'name' as a string, :"name" as an identifier),
    # so any character in a password is safe
    psql -q -v ON_ERROR_STOP=1 \
        -v username="$USERNAME" \
        -v database="$DATABASE" \
        -v password="$PASSWORD" <<'SQL'
        -- Role
        SELECT format('CREATE ROLE %I LOGIN', :'username')
        WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'username') \gexec

        ALTER ROLE :"username" WITH LOGIN PASSWORD :'password';

        -- Database, owned by the app's role
        SELECT format('CREATE DATABASE %I OWNER %I', :'database', :'username')
        WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'database') \gexec

        ALTER DATABASE :"database" OWNER TO :"username";

        -- Every role can connect to every database by default; only the owner (and the
        -- superuser) should reach this one
        REVOKE CONNECT ON DATABASE :"database" FROM PUBLIC;
SQL

    echo "Provisioned $DATABASE"
done