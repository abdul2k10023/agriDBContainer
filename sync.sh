#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .cache
: "${PI_KEY:?Set PI_KEY to the authorized identity path}"
rsync -at --itemize-changes -e "ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 -i $PI_KEY -o IdentitiesOnly=yes" 'abdul@192.168.178.30:sensor_collector.log*' .cache/
for file in .cache/sensor_collector.log*; do
    fingerprint=$(sha256sum "$file")
    state=".cache/imported-$(basename "$file")"
    if [[ ! -f $state || $(cat "$state") != "$fingerprint" ]]; then
        python3 ingest.py "$file"
        echo "$fingerprint" > "$state"
    fi
done
