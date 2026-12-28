# Where one's own agents live: Claude Code, tmux and VS Code in the browser, and
# what they build with. Nobody is root in here once it runs, so other tools go in
# the home folder, with mise.
FROM scottyjoe9/code-server:v1.1.31
USER root
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends build-essential pkg-config unzip xz-utils bzip2 file less vim-tiny python3-venv \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL https://mise.run | MISE_INSTALL_PATH=/usr/local/bin/mise sh
# Those are for a cluster.
RUN rm -rf /etc/claude-skills /usr/local/bin/k8s-run /usr/local/bin/k8s-dev /usr/local/bin/kubectl /usr/local/bin/op \
 && sed -i '/k8s-run/d; /kubectl/d' /etc/zsh/zshrc \
 && install -d -o node -g node /data /data/home /data/workspace /data/code-server
COPY managed-settings.json /etc/claude-code/managed-settings.json
COPY nas-run /usr/local/bin/nas-run
COPY skills /opt/dispatch/skills
COPY hooks /opt/dispatch/hooks
COPY general-role.md start.sh statusline.sh /opt/dispatch/
USER node
# The agent server uses the same paths, and tmux's socket.
ENV HOME=/data/home \
    PATH=/data/home/.local/bin:/data/home/.local/share/mise/shims:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LANG=C.UTF-8 LC_ALL=C.UTF-8 \
    CLAUDE_CONFIG_DIR=/data/home/.claude-home \
    TMUX_TMPDIR=/data/home/.tmux-socket \
    CLAUDE_CODE_NO_FLICKER=1 \
    GITSTATUS_CACHE_DIR=/tmp/gitstatus
WORKDIR /data/workspace
ENTRYPOINT ["/bin/bash", "/opt/dispatch/start.sh"]
