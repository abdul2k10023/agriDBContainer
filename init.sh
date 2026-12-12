#!/bin/sh
set -eu
psql -v ON_ERROR_STOP=1 -U agri -d moisture -v reader="$READER_PASSWORD" -f /schema.sql
