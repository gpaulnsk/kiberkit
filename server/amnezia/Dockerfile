# Kiberkit AmneziaWG userspace server image (pinned base digest).
# Same daemon/tools as the existing amnezia-wg container, plus network tools
# needed by start.sh inside the container (host network namespace).
FROM amneziavpn/amneziawg-go@sha256:cbafc02b8373a83f428272db6d8001b37bc02e6211cbd8c0cb4e2e3759b12b72

LABEL maintainer="Kiberkit"

RUN apk add --no-cache bash iproute2 iptables

RUN mkdir -p /opt/amnezia
ENTRYPOINT ["/bin/sh"]
CMD ["/opt/amnezia/start.sh"]
