# Where one's own agents live: Claude Code, tmux and VS Code in the browser.
FROM scottyjoe9/code-server:v1.1.31
USER root
# Those are for a cluster.
RUN rm -rf /etc/claude-skills /usr/local/bin/k8s-run /usr/local/bin/k8s-dev /usr/local/bin/kubectl \
 && install -d -o node -g node /data /data/home /data/workspace /data/code-server
COPY managed-settings.json /etc/claude-code/managed-settings.json
COPY skills /opt/dispatch/skills
COPY hooks /opt/dispatch/hooks
COPY general-role.md start.sh /opt/dispatch/
USER node
# The agent server uses the same paths, and tmux's socket.
ENV HOME=/data/home \
    PATH=/data/home/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LANG=C.UTF-8 LC_ALL=C.UTF-8 \
    CLAUDE_CONFIG_DIR=/data/home/.claude-home \
    TMUX_TMPDIR=/data/home/.tmux-socket \
    GITSTATUS_CACHE_DIR=/tmp/gitstatus
WORKDIR /data/workspace
ENTRYPOINT ["/bin/bash", "/opt/dispatch/start.sh"]
