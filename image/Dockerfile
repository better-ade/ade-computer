# ade-computer: Ubuntu 24.04 with an XFCE desktop (seen through noVNC, behind a password) and ADE installed.
# Everything is installed by install.sh (the same script a plain Ubuntu machine runs): --desktop, then --tools. One
# Dockerfile for both architectures CI and the release build: install.sh reads the architecture from dpkg and takes its
# pins from versions.env. No build argument; nothing here is a secret. Build: docker build -t ade-computer image
FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
COPY install.sh packages.txt start.sh health.sh schedules.sh terminal.sh start-here.sh novnc-proxy.py desktop-mcp.py /usr/local/lib/ade-computer/
RUN bash /usr/local/lib/ade-computer/install.sh --desktop
COPY versions.env chromium.sh code.sh apps.sh third-party.txt /usr/local/lib/ade-computer/
RUN ADE_COMPUTER_IMAGE=1 bash /usr/local/lib/ade-computer/install.sh --tools
ENV LANG=C.UTF-8 DISPLAY=:1 PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright DISABLE_AUTOUPDATER=1 ADE_NO_AUTO_UPDATE=1 \
    ADE_NO_CLAUDE_UPDATE=1 JAVA_HOME=/opt/java
LABEL org.opencontainers.image.source="https://github.com/better-ade/ade-computer" \
      org.opencontainers.image.description="An isolated computer for ADE: Ubuntu 24.04, an XFCE desktop through noVNC, ADE installed. Each program keeps its own licence: /usr/local/share/ade-computer/third-party.txt"
USER ade
WORKDIR /home/ade
VOLUME /home/ade
EXPOSE 6080
HEALTHCHECK --interval=10s --timeout=10s --start-period=60s --retries=3 CMD ["/usr/local/bin/ade-computer-health"]
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/ade-computer-start"]
