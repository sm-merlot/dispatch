#!/bin/sh
# Starts the echo client of slixmpp-omemo, an implementation of OMEMO that
# isn't ours, as bob on the Prosody of dev/prosody/up.sh. Then run
# OMEMO_ECHO=1 XMPP_TEST=... flutter test test/xmpp/client_live_test.dart
set -e
apt-get install -y -qq git python3-pip python3-venv > /tmp/apt2.log 2>&1
python3 -m venv /tmp/echo && /tmp/echo/bin/pip install -q slixmpp slixmpp-omemo
git clone -q --depth 1 https://github.com/Syndace/slixmpp-omemo.git /tmp/slixmpp-omemo
cd /tmp && SSL_CERT_FILE=/tmp/certs/localhost.crt nohup /tmp/echo/bin/python /tmp/slixmpp-omemo/examples/echo_client.py \
  -u bob@localhost -p pw-bob -d /tmp/echo.json -v > /tmp/echo.log 2>&1 &
sleep 6
