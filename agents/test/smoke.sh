#!/bin/bash
# Tries compose.yaml from nothing, in Docker, but without Tailscale: a stand-in
# holds its network, with a certificate of our own. A stand-in for Claude
# answers what it is told. The two servers are built from this repo.
#   agents/test/smoke.sh          keeps the images it made: dispatch-chat, dispatch-workspace
set -euo pipefail
cd "$(dirname "$0")/.."
host=dispatch.test.ts.net
tmp=$(mktemp -d)
(cd ../server && for s in agent-server board-server; do CGO_ENABLED=0 go build -ldflags "-X main.version=test" -o "$tmp/$s" "./cmd/$s"; done)
docker build -q -t scottyjoe9/dispatch-chat:latest chat
docker build -q -t scottyjoe9/dispatch-workspace:latest workspace
printf 'FROM scottyjoe9/agent-server:0.16.0\nCOPY agent-server /usr/local/bin/agent-server\n' | docker build -q -t scottyjoe9/agent-server:latest -f - "$tmp"
printf 'FROM scottyjoe9/board-server:latest\nCOPY board-server /board-server\n' | docker build -q -t scottyjoe9/board-server:latest -f - "$tmp"
docker pull -q alpine:3

mkdir "$tmp/certs" "$tmp/notes"
echo "buy milk" > "$tmp/notes/list.md" && chmod 777 "$tmp/notes"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$host" -addext "subjectAltName=DNS:$host" \
  -keyout "$tmp/certs/$host.key" -out "$tmp/certs/$host.crt" 2>/dev/null
# As someone fills it in, by hand.
sed -e "s/dispatch.CHANGE-ME.ts.net/$host/" \
  -e 's/&user CHANGE-ME/\&user sam/' -e 's/&password CHANGE-ME/\&password a-long-password/' \
  -e 's/&token CHANGE-ME/\&token 0123456789abcdef0123456789abcdef/' -e 's/&name CHANGE-ME/\&name Sam/' \
  -e "s|# - /mnt/tank/notes|- $tmp/notes|" -e 's#&timezone CHANGE-ME#\&timezone Australia/Sydney#' compose.yaml > "$tmp/compose.yaml"
cat > "$tmp/stand-in.yaml" <<EOF
services:
  tailscale:
    image: alpine:3
    entrypoint: [sh, -c, "cp /made/* /certs/ && chmod 600 /certs/*.key && exec sleep infinity"]
    init: true
    volumes: ["$tmp/certs:/made:ro"]
    networks: {default: {aliases: [$host]}}
EOF
dc() { docker compose -p smoke -f "$tmp/compose.yaml" -f "$tmp/stand-in.yaml" "$@"; }
finish() {
  rc=$?
  [ $rc = 0 ] || { dc ps -a; dc logs --no-color --tail 80; }
  dc down -v -t 5 >/dev/null 2>&1 || true
  rm -rf "$tmp"
  exit $rc
}
trap finish EXIT
dc up -d --pull never --quiet-pull --wait --wait-timeout 120 || true

echo "== what is in place"
dc exec -T workspace claude --version
[ "$(dc exec -T workspace sh -c 'stat -c %U /data/home /data/workspace/.agents | sort -u')" = node ]
[ "$(dc exec -T workspace sh -c 'cat notes/list.md && echo yes > notes/new.md')" = "buy milk" ] && [ "$(cat "$tmp/notes/new.md")" = yes ]
dc cp test/claude.sh workspace:/tmp/claude
dc exec -T workspace sh -c 'rm /data/home/.local/bin/claude && cp /tmp/claude /data/home/.local/bin/claude && chmod +x /data/home/.local/bin/claude'

echo "== nas-run, with this machine as the NAS"
mkdir -p "$tmp/bin" "$tmp/home/.config"
printf '#!/bin/bash\nshift 3\nexec bash -c "$*"\n' > "$tmp/bin/ssh" && chmod +x "$tmp/bin/ssh"
echo host=nas > "$tmp/home/.config/nas-run"
nas_run() { HOME=$tmp/home NAS_RUN_CONTAINER=$(dc ps -q workspace) PATH=$tmp/bin:$PATH workspace/nas-run --image alpine:3 --dir /data/workspace "$@"; }
[ "$(nas_run 'echo "it'"'"'s $(id -u)" > made && cat made')" = "it's 1000" ]
[ "$(dc exec -T workspace cat made)" = "it's 1000" ]
rc=0; nas_run 'exit 7' || rc=$?; [ $rc = 7 ]

client() {
  docker run --rm --network smoke_default -v "$tmp/certs/$host.crt:/ca.crt:ro" -v "$PWD/test/client.py:/client.py:ro" \
    -e "HOST=$host" --entrypoint python3 scottyjoe9/dispatch-chat:latest -u /client.py "$@"
}
dc exec -T workspace sh -c "mise --version && gcc --version | head -1 && python3 -m venv /tmp/v"
[ "$(echo '{"rate_limits":{"five_hour":{"used_percentage":12.4,"resets_at":4102444800},"seven_day":{"used_percentage":3,"resets_at":4102444800}},"model":{"display_name":"Opus"}}' \
  | dc exec -T workspace /usr/local/bin/claude-statusline.sh)" = "5h: 12% | 7d: 3% | Opus" ]
client first
echo "== after an update: other containers, the same data"
dc up -d --pull never --force-recreate --wait --wait-timeout 120 || true
client again
echo "== only the door is open"
[ "$(dc exec -T tailscale netstat -tln | awk '/LISTEN/ && $4 !~ /^127/ {sub(/.*:/, "", $4); print $4}' | sort -nu | xargs)" = "443 5222 8443" ]
echo "All good"
