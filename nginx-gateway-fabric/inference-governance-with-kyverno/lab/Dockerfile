# Toolbox: every tool the demo runs, plus its own Docker daemon. lab/toolbox starts it as a
# long-running "lab" container and runs every make target inside it, so the host only needs
# Docker, make and git. The kind cluster's nodes are containers of the inner daemon.
#
# Docker-in-Docker rather than mounting the host's Docker socket: some Docker Desktop setups
# (Enhanced Container Isolation) refuse socket mounts and host networking, but allow a privileged
# dind. The base images are pinned here by digest; kind and helm come from versions.env, and
# Kyverno / Policy Reporter come from setup/cluster/Chart.yaml (passed as build args by lab/toolbox).
FROM registry.k8s.io/kubectl:v1.37.1@sha256:b7cab618e281b1ee7484e7b706a96e2135fbb6e072c2a573a7dab4e87d7f2385 AS kubectl
FROM mikefarah/yq:4.54.1@sha256:4b3d9475d65571d28cbb19544d3820ec2945e4c8b2f18279394282b8dc3a592e AS yq

FROM docker:29.8.1-dind@sha256:3f3c01aaaebf7cce837356b688b7c059a4749f10bd7660dec7c58fc454a283f0
ARG KIND_VERSION
ARG HELM_VERSION
ARG TARGETARCH

# Alpine packages are current for these. kubectl, helm, yq, kind and kyverno lag behind, so they
# come from upstream below.
RUN apk add --no-cache asciinema bash coreutils curl diffutils gawk git grep jq make ncurses \
      python3 sed shellcheck tar yamllint

# kind and helm from their releases, checked against the published checksums.
RUN set -eux; \
    base="https://github.com/kubernetes-sigs/kind/releases/download/${KIND_VERSION}/kind-linux-${TARGETARCH}"; \
    curl -fsSLo /usr/local/bin/kind "$base"; \
    echo "$(curl -fsSL "$base.sha256sum" | cut -d' ' -f1)  /usr/local/bin/kind" | sha256sum -c -; \
    chmod +x /usr/local/bin/kind; \
    tgz="helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "https://get.helm.sh/$tgz"; \
    echo "$(curl -fsSL "https://get.helm.sh/$tgz.sha256sum" | cut -d' ' -f1)  $tgz" | sha256sum -c -; \
    tar -xzf "$tgz" --strip-components=1 -C /usr/local/bin "linux-${TARGETARCH}/helm"; \
    rm -f "/tmp/$tgz"

COPY --from=kubectl /bin/kubectl /usr/local/bin/kubectl
COPY --from=yq /usr/bin/yq /usr/local/bin/yq

# Kyverno CLI (matching the kyverno chart's appVersion, checked against the release checksums) and
# the preloaded container images rendered from the kyverno and policy-reporter charts in
# setup/cluster/Chart.yaml. Persisted under /etc/ so `images.sh load` and `install.sh` work offline.
ARG KYVERNO_CHART_VERSION
ARG POLICY_REPORTER_CHART_VERSION
RUN set -eux; \
    helm show chart kyverno --repo https://kyverno.github.io/kyverno \
      --version "${KYVERNO_CHART_VERSION:?}" > /tmp/kyverno-chart.yaml; \
    kyverno_version=$(yq '.appVersion' /tmp/kyverno-chart.yaml); \
    test -n "$kyverno_version" && test "$kyverno_version" != "null"; \
    case "${TARGETARCH}" in \
      amd64) arch=x86_64 ;; \
      arm64) arch=arm64 ;; \
      *) echo "unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    tgz="kyverno-cli_${kyverno_version}_linux_${arch}.tar.gz"; \
    base="https://github.com/kyverno/kyverno/releases/download/${kyverno_version}"; \
    cd /tmp; \
    curl -fsSLO "${base}/${tgz}"; \
    curl -fsSL "${base}/checksums.txt" > /tmp/checksums.txt; \
    awk -v f="$tgz" '$2 == f {print $1 "  " $2}' /tmp/checksums.txt > "${tgz}.sha256"; \
    test -s "${tgz}.sha256"; \
    sha256sum -c "${tgz}.sha256"; \
    tar -xzf "$tgz" -C /usr/local/bin kyverno; \
    chmod +x /usr/local/bin/kyverno; \
    printf 'KYVERNO_VERSION=%s\n' "$kyverno_version" > /etc/chart-versions.env; \
    helm template kyverno kyverno --repo https://kyverno.github.io/kyverno \
      --version "${KYVERNO_CHART_VERSION}" \
      --set crds.install=false \
      --set crds.migration.enabled=false \
      --set "webhooksCleanup.image.tag=${kyverno_version}" \
      --set "test.image.tag=${kyverno_version}" > /tmp/kyverno-rendered.yaml; \
    helm template policy-reporter policy-reporter --repo https://kyverno.github.io/policy-reporter \
      --version "${POLICY_REPORTER_CHART_VERSION:?}" \
      --set ui.enabled=true \
      --set plugin.kyverno.enabled=true > /tmp/policy-reporter-rendered.yaml; \
    yq eval --no-doc '.. | select(tag == "!!map") | (.containers[]?, .initContainers[]?) | .image | select(. != null)' \
      /tmp/kyverno-rendered.yaml /tmp/policy-reporter-rendered.yaml \
      | sort -u > /etc/chart-images.txt; \
    test -s /etc/chart-images.txt; \
    rm -rf "/tmp/$tgz" "/tmp/${tgz}.sha256" /tmp/checksums.txt \
      /tmp/kyverno-chart.yaml /tmp/kyverno-rendered.yaml /tmp/policy-reporter-rendered.yaml \
      /root/.cache/helm

# The clips print colors and clear the screen.
ENV TERM=xterm-256color

# The inner Docker daemon listens on its unix socket only: every docker call goes through it
# (`docker exec <lab> docker ...`, and kind). With no command, the base image's entrypoint would
# also open TCP 2375 (or 2376 with TLS) on every address in the lab, reachable from kind's pods.
# Naming dockerd here keeps the entrypoint's init and iptables setup, without the TCP listener.
CMD ["dockerd", "--host=unix:///var/run/docker.sock"]
