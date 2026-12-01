# Local/CI visualization only. No production installation or hardware access.
FROM debian:trixie-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends bash zsh fzf util-linux passwd \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --shell /bin/bash pi
WORKDIR /opt/pi
COPY bin/pi-status bin/pi-panctl ./bin/
COPY shell/ ./shell/
COPY tests/test_status.sh ./tests/
COPY docker/ ./docker/
RUN chmod 0755 docker/entrypoint.sh docker/pi-scenario docker/smoke-test.sh \
    && printf '#!/bin/sh\nexec /opt/pi/bin/pi-status "$@"\n' > /usr/local/bin/pi-status \
    && chmod 0755 /usr/local/bin/pi-status \
    && ln -s /opt/pi/docker/pi-scenario /usr/local/bin/pi-scenario
ENV LANG=C.UTF-8 LC_ALL=C.UTF-8 TERM=xterm-256color \
    HOME=/home/pi USER=pi LOGNAME=pi ZDOTDIR=/opt/pi/docker/zsh \
    PI_STATUS_CACHE=/tmp/pi-demo/snapshot PI_STATUS_FONT=auto
USER pi
WORKDIR /home/pi
ENTRYPOINT ["/opt/pi/docker/entrypoint.sh"]
CMD ["bash"]
