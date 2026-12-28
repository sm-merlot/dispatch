#!/bin/bash
# Starts one half of this image (compose.yaml):
#   chat   Prosody and the bot that makes contacts of the agents
#   door   nginx, which lets the app and the browser in
# Both use the certificate in /certs, <DISPATCH_HOST>.crt and .key, and take a
# new one when it changes.
set -euo pipefail

host=${DISPATCH_HOST:?the Tailscale name of this machine, as in dispatch.tail1234.ts.net}
[[ "$host" =~ ^[a-z0-9-]+(\.[a-z0-9-]+)+$ ]] || { echo "DISPATCH_HOST must be a full name in small letters, not \"$host\"" >&2; exit 1; }

sum() { cat "/certs/$host.crt" "/certs/$host.key" 2>/dev/null | md5sum; }
for (( i = 0; ; i++ )); do
  [ -s "/certs/$host.crt" ] && [ -s "/certs/$host.key" ] && break
  (( i % 12 )) || echo "waiting for the certificate of $host: is Tailscale connected, and are HTTPS certificates on?"
  sleep 5
done
was=$(sum)
# Runs $@ when there is another certificate.
renewed() {
  while sleep 60; do
    [ "$(sum)" = "$was" ] && continue
    was=$(sum)
    echo "new certificate"
    "$@" || true
  done
}

case "${1:-chat}" in
  door)
    sed "s/DISPATCH_HOST/$host/g" /opt/dispatch/door.conf > /etc/nginx/nginx.conf
    nginx -t
    renewed nginx -s reload &
    exec nginx -g 'daemon off;'
    ;;
  chat)
    user=${DISPATCH_USER:?the name to sign in with}
    [[ "$user" =~ ^[a-z0-9._-]+$ ]] || { echo "DISPATCH_USER: small letters and digits only" >&2; exit 1; }
    [ "${#DISPATCH_PASSWORD}" -ge 10 ] || { echo "DISPATCH_PASSWORD needs at least 10 characters" >&2; exit 1; }
    : "${AGENT_TOKEN:?}"
    as_prosody() { setpriv --reuid=prosody --regid=prosody --init-groups env HOME=/var/lib/prosody "$@"; }
    certs() { # readable by Prosody only
      install -d -o prosody -g prosody -m 700 /run/dispatch /run/dispatch/certs
      install -o prosody -g prosody -m 600 "/certs/$host.crt" "/certs/$host.key" /run/dispatch/certs/
    }
    certs
    chown prosody:prosody /var/lib/prosody
    as_prosody prosodyctl check config || true
    # Also when there is one: the password is what the settings say. The rest of
    # the account stays.
    as_prosody prosodyctl register "$user" "$host" "$DISPATCH_PASSWORD"
    unset DISPATCH_PASSWORD
    export COMPONENT_JID="claude.$host" COMPONENT_SECRET=local-only OWNER_JID="$user@$host" OWNER_NAME="${OWNER_NAME:-$user}"
    as_prosody prosody -F &
    prosody=$!
    as_prosody python3 -u /opt/dispatch/bot.py &
    renew() { certs; kill -HUP "$prosody"; }
    renewed renew &
    trap 'kill $(jobs -p) 2>/dev/null; wait' TERM INT
    # When one ends, Docker starts both again.
    wait -n "$prosody" %2 || true
    kill $(jobs -p) 2>/dev/null || true
    exit 1
    ;;
  *) echo "chat or door, not $1" >&2; exit 2 ;;
esac
