#!/bin/bash
set -euC
umask 077
{
    for name in DB_PASSWORD READER_PASSWORD GRAFANA_PASSWORD; do
        echo "$name=$(openssl rand -hex 24)"
    done
} > .env
