set -e
echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99root
apt-get update -qq; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq prosody python3-venv openssl >/tmp/apt.log 2>&1 || tail -5 /tmp/apt.log
mkdir -p /tmp/pd /tmp/certs
openssl req -x509 -newkey rsa:2048 -nodes -days 9 -subj /CN=localhost -addext subjectAltName=DNS:localhost -keyout /tmp/certs/localhost.key -out /tmp/certs/localhost.crt 2>/dev/null
C="--config $PWD/srv/prosody.cfg.lua"
for u in alice bob; do prosodyctl --root $C register $u localhost pw-$u || true; done
nohup prosody --root $C -F >/tmp/prosody.out 2>&1 &
python3 -m venv /tmp/v && /tmp/v/bin/pip -q install slixmpp-omemo 2>&1 | tail -3
sleep 2; prosodyctl --root $C about | head -3; tail -5 /tmp/prosody.log /tmp/prosody.out; /tmp/v/bin/pip list 2>/dev/null | grep -iE 'slix|omemo|memo'
