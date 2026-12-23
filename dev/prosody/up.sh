#!/bin/sh
# A private Prosody on localhost:5222 for the live XMPP tests, for a
# throwaway pod running as root. Accounts alice, bob, carol and dave, passwords
# pw-<name>; certificate /tmp/certs/localhost.crt.
set -e
here=$(cd "$(dirname "$0")" && pwd)
echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99root
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq prosody openssl > /tmp/apt.log 2>&1 || { tail -n 5 /tmp/apt.log; command -v prosody; }
mkdir -p /tmp/pd /tmp/certs
openssl req -x509 -newkey rsa:2048 -nodes -days 9 -subj /CN=localhost -addext subjectAltName=DNS:localhost \
  -keyout /tmp/certs/localhost.key -out /tmp/certs/localhost.crt 2>/dev/null
for u in alice bob carol dave; do prosodyctl --root --config "$here/prosody.cfg.lua" register $u localhost pw-$u; done
nohup prosody --root --config "$here/prosody.cfg.lua" -F > /tmp/prosody.out 2>&1 &
sleep 2
grep -q "Activated service 'c2s'" /tmp/prosody.log && echo "Prosody is up"
