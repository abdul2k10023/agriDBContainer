#!/bin/bash
set -euC
umask 077
: "${1:?Supply the path to the SSH identity authorized on the Pi}"
test -r "$1"
{
    for name in DB_PASSWORD READER_PASSWORD GRAFANA_PASSWORD; do
        echo "$name=$(openssl rand -hex 24)"
    done
    echo "PI_KEY=$(realpath "$1")"
} > .env
