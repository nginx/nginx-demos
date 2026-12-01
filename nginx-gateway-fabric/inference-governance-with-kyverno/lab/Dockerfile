# Toolbox: every tool the demo runs, plus its own Docker daemon. lab/toolbox starts it as a
# long-running "lab" container and runs every make target inside it, so the host only needs
# Docker, make and git. The kind cluster's nodes are containers of the inner daemon.
#
# Docker-in-Docker rather than mounting the host's Docker socket: some Docker Desktop setups
# (Enhanced Container Isolation) refuse socket mounts and host networking, but allow a privileged
# dind. The base images are pinned here by digest; kind and helm come from versions.env (build
# args), and Kyverno and Policy Reporter from setup/cluster/Chart.yaml (the `chart` build context).
# lab/toolbox passes both.
FROM registry.k8s.io/kubectl:v1.37.1@sha256:b7cab618e281b1ee7484e7b706a96e2135fbb6e072c2a573a7dab4e87d7f2385 AS kubectl
FROM mikefarah/yq:4.54.1@sha256:4b3d9475d65571d28cbb19544d3820ec2945e4c8b2f18279394282b8dc3a592e AS yq
# Checks the Kyverno CLI's Sigstore signature below. Only used while building; the lab doesn't get it.
FROM ghcr.io/sigstore/cosign/cosign:v3.1.6@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 AS cosign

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

# The Kyverno and Policy Reporter charts in setup/cluster/Chart.yaml are the only Kyverno pins.
# From them, this step:
# - writes the chart versions and repositories, and the Kyverno version (the kyverno chart's
#   appVersion), to /etc/chart-versions.env for setup/cluster/install.sh and images.sh;
# - installs the Kyverno CLI of that version for `make test`, after checking its Sigstore signature
#   was made by Kyverno's release workflow for that tag (a checksum from the same release page
#   wouldn't catch a replaced release);
# - lists every image the two charts run, as the lab installs them, in /etc/chart-images.txt, so
#   `make images` can preload them and the cluster runs offline.
RUN --mount=type=bind,from=chart,source=Chart.yaml,target=/chart/Chart.yaml \
    --mount=type=bind,from=cosign,source=/ko-app/cosign,target=/usr/local/bin/cosign \
    set -eux -o pipefail; \
    chart() { yq -e ".dependencies[] | select(.name == \"$1\") | .$2" /chart/Chart.yaml; }; \
    kyverno_chart=$(chart kyverno version); \
    kyverno_repo=$(chart kyverno repository); \
    policy_reporter_chart=$(chart policy-reporter version); \
    policy_reporter_repo=$(chart policy-reporter repository); \
    kyverno_version=$(helm show chart kyverno --repo "$kyverno_repo" --version "$kyverno_chart" | yq -e .appVersion); \
    printf '%s=%s\n' \
      KYVERNO_CHART_VERSION "$kyverno_chart" KYVERNO_CHART_REPO "$kyverno_repo" \
      POLICY_REPORTER_CHART_VERSION "$policy_reporter_chart" POLICY_REPORTER_CHART_REPO "$policy_reporter_repo" \
      KYVERNO_VERSION "$kyverno_version" > /etc/chart-versions.env; \
    case "${TARGETARCH}" in \
      amd64) arch=x86_64 ;; \
      arm64) arch=arm64 ;; \
      *) echo "unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    tgz="kyverno-cli_${kyverno_version}_linux_${arch}.tar.gz"; \
    base="https://github.com/kyverno/kyverno/releases/download/${kyverno_version}"; \
    cd /tmp; \
    curl -fsSLO "${base}/${tgz}"; \
    curl -fsSLO "${base}/${tgz}.sigstore.json"; \
    cosign verify-blob "$tgz" --bundle "${tgz}.sigstore.json" \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com \
      --certificate-identity "https://github.com/kyverno/kyverno/.github/workflows/release.yaml@refs/tags/${kyverno_version}"; \
    tar -xzf "$tgz" -C /usr/local/bin kyverno; \
    chmod +x /usr/local/bin/kyverno; \
    helm template kyverno kyverno --repo "$kyverno_repo" --version "$kyverno_chart" \
      --set crds.install=false \
      --set crds.migration.enabled=false \
      --set "webhooksCleanup.image.tag=${kyverno_version}" \
      --set "test.image.tag=${kyverno_version}" > /tmp/kyverno-rendered.yaml; \
    helm template policy-reporter policy-reporter --repo "$policy_reporter_repo" --version "$policy_reporter_chart" \
      --set ui.enabled=true \
      --set plugin.kyverno.enabled=true > /tmp/policy-reporter-rendered.yaml; \
    yq eval --no-doc '.. | select(tag == "!!map") | (.containers[]?, .initContainers[]?) | .image | select(. != null)' \
      /tmp/kyverno-rendered.yaml /tmp/policy-reporter-rendered.yaml \
      | sort -u > /etc/chart-images.txt; \
    test -s /etc/chart-images.txt; \
    rm -rf /tmp/* /root/.cache/helm /root/.sigstore

# The clips print colors and clear the screen.
ENV TERM=xterm-256color

# The inner Docker daemon listens on its unix socket only: every docker call goes through it
# (`docker exec <lab> docker ...`, and kind). With no command, the base image's entrypoint would
# also open TCP 2375 (or 2376 with TLS) on every address in the lab, reachable from kind's pods.
# Naming dockerd here keeps the entrypoint's init and iptables setup, without the TCP listener.
CMD ["dockerd", "--host=unix:///var/run/docker.sock"]
