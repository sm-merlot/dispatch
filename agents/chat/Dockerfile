# The chat server of one's own agents, and the way in: see start.sh.
FROM prosodyim/prosody:13.0
USER root
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends python3 python3-pip python3-aiohttp python3-pil nginx-light libnginx-mod-stream \
 && pip3 install -q --no-cache-dir --break-system-packages slixmpp==1.17.0 \
 && rm -rf /var/lib/apt/lists/*
COPY prosody.cfg.lua /etc/prosody/prosody.cfg.lua
COPY modules /opt/dispatch/modules
COPY bot.py door.conf start.sh /opt/dispatch/
ENTRYPOINT ["/bin/bash", "/opt/dispatch/start.sh"]
CMD ["chat"]
