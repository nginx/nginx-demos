# NVIDIA NemoClaw with NGINX Gateway Fabric

[NVIDIA NemoClaw](https://github.com/NVIDIA/NemoClaw) runs an AI agent, [OpenClaw](https://github.com/openclaw/openclaw) by default, in an [NVIDIA OpenShell](https://github.com/NVIDIA/OpenShell) sandbox. NemoClaw's v1 branch adds a Kubernetes mode, and this demo runs it there with [NGINX Gateway Fabric](https://github.com/nginx/nginx-gateway-fabric) as the agent's gateway.

The agent publishes a daily recap of three news feeds as a small website. The sandbox's policy sends every call the agent makes through one Gateway, `agent-gateway`, which fronts the agent's model, a pool of small models that writes the per-item summaries, and the site the agent publishes to. NGINX checks a key on every model call, caps how many model calls run at once on the GPU, logs each call as a JSON line, and accepts the agent's uploads. A second Gateway, `site-gateway`, serves the site to the browser.

The cluster is a local [kind](https://kind.sigs.k8s.io/) cluster. The agent's model runs in [Ollama](https://ollama.com) on the Docker host's GPU, outside the cluster, and two [vLLM](https://github.com/vllm-project/vllm) pods run on CPU in the cluster for the summaries.

| Gateway | Listener | Route | Backend |
|---|---|---|---|
| `agent-gateway` | `:80` | `POST /v1/chat/completions`, `GET /v1/models`, with a key check and a cap of two calls in flight | Ollama, on the Docker host |
| `agent-gateway` | `:80` | `PUT /inbox/<name>.tar.gz`, with a separate upload key and a 20 MB body limit | recap-site |
| `agent-gateway` | `:8000` | `POST /v1/chat/completions`, `GET /v1/models`, with the key check | InferencePool of two vLLM pods, behind the llm-d router |
| `site-gateway` | `:80` (NodePort 30089) | `GET` and `HEAD` | recap-site, on <http://127.0.0.1:8089/> |

## Requirements

- Docker with the containerd image store and about 16 GB of memory for its containers. The cluster reaches Ollama as `host.docker.internal`, the name Docker gives its host.
- [`kind`](https://kind.sigs.k8s.io/docs/user/quick-start/#installation), [`kubectl`](https://kubernetes.io/docs/tasks/tools/), and [`helm`](https://helm.sh/docs/intro/install/).
- [Ollama](https://ollama.com/download) on the Docker host, with a GPU and the agent's model:

  ```console
  ollama pull qwen3.6:35b-a3b-nvfp4
  ```

- The NemoClaw CLI and its OpenClaw image. NemoClaw v1, which adds the Kubernetes mode, has no published release yet, so both are built from source: see [`common/build-nemoclaw.md`](common/build-nemoclaw.md). That leaves two variables to set:

  ```console
  export NEMOCLAW_SRC=/path/to/NemoClaw
  export NEMOCLAW_BIN=$NEMOCLAW_SRC/dist/<os>_<arch>/bin   # the folder the build made
  ```

## Quick start

```console
./up.sh
./try.sh
```

`./up.sh` builds everything and is safe to re-run. The first run pulls about 3 GB for vLLM and downloads the small model, so it takes a while. The site is on <http://127.0.0.1:8089/>, and `./down.sh` deletes the cluster.

`./try.sh` runs every test; `./try.sh bypass checks` runs some of them:

| Test | What it shows |
|---|---|
| `model-call` | One model call through `agent-gateway`, and the same call in the NGINX log |
| `bypass` | Checks that every call goes through NGINX: from the sandbox, the agent tries each route to a model or the site that skips NGINX (Ollama by name and by IP, its admin API, a vLLM pod directly, recap-site's upload port, a host the policy doesn't list), and OpenShell blocks each one |
| `config` | One controller, two Gateways with their own NGINX, the config NGINX Gateway Fabric generated for the model route, and the JSON access log |
| `checks` | The key check (401), the GPU cap (two 200s and two 429s from four long calls at once), the upload key, and route status |
| `publish` | The daily recap by hand: fetch and summarize the feeds, the agent writes the overview, the page is rendered and uploaded, and the site shows it |
| `pool` | How the llm-d router spreads load, losing a vLLM pod mid-run, and losing the router (NGINX fails open) |

## Testing without a GPU or NemoClaw

`./up.sh --mock` builds the same cluster with simulated models in place of the real ones, and no NemoClaw. [llm-d-inference-sim](https://github.com/llm-d/llm-d-inference-sim) stands in for Ollama and for the two vLLM pods: it serves the OpenAI API and publishes the vLLM metrics the llm-d router reads. Then `tests/mock.sh` checks everything NGINX does, from a short-lived pod that stands in for the sandbox's supervisor, and fails on the first check that doesn't pass:

- the key check (401) and the GPU cap (two 200s and two 429s from four calls at once)
- that Ollama's admin API has no route (404)
- uploads: without the key (401), with a bad file name (404), and with the key, until the `site-gateway` Gateway serves the new build
- that recap-site's NetworkPolicy blocks every pod except the Gateways'
- the InferencePool, with the router up and with it scaled to zero, when NGINX fails open

```console
./up.sh --mock
tests/mock.sh
```

It needs about 4 GB of Docker's memory, and nothing besides Docker, `kind`, `kubectl`, and `helm`. `tests/ci.sh` is the repository's CI smoke test: it runs without a cluster, parses every manifest, and tests recap-site's deployer on crafted uploads (`tests/deployer.sh`).

## The blog series

The demo goes with a four-part blog series, *NVIDIA NemoClaw with NGINX Gateway Fabric*, on the NGINX community blog. Each post covers one piece of it:

| Part | Post | Covers | Tests |
|---|---|---|---|
| 1 | Running the sandbox on Kubernetes | NemoClaw's Kubernetes mode, how the sandbox's policy sends every call through NGINX, the bypass test | `model-call`, `bypass` |
| 2 | Two Gateways and the model route | One controller and two Gateways, the model route, the generated NGINX config | `config` |
| 3 | Checking model calls and uploads | Snippets for the key check and the GPU cap, route status, the upload route | `checks`, `publish` |
| 4 | Serving small models from an InferencePool | The pool, the llm-d router, failover, sizing | `pool` |

## Layout

```text
k8s/
  gateways.yaml      both Gateways, their NginxProxy, routes, SnippetsFilters, and policies
  ngf-values.yaml    NGINX Gateway Fabric's Helm values: snippets and the Inference Extension on
  recap-site.yaml    NGINX Open Source serving the site, and the deployer that publishes uploads
  model-servers.yaml two vLLM pods on CPU, and the router's certificate
  router-values.yaml the llm-d router's Helm values; the chart creates the InferencePool
  mock/              simulated models for ./up.sh --mock
deployment.yaml      the NemoClaw config: the sandbox, its network policy, and its model providers
recap/               the recap toolkit copied into the sandbox, and the agent's instructions
common/              the kind cluster, the shared settings, and the NemoClaw and OpenClaw helpers
tests/               what try.sh runs, tests/mock.sh for mock mode, and tests/ci.sh for CI
up.sh, try.sh, down.sh
recap-schedule.sh    the two daily cron jobs in the sandbox
recover.sh           replaces a dead sandbox and catches up on a missed recap
```

## Names, ports, and keys

The cluster is `nemoclaw-ngf` (kubectl context `kind-nemoclaw-ngf`), with a local registry, `kind-registry-ngf`, on `127.0.0.1:5002`. The site uses port 8089 on `127.0.0.1`, through the `site-gateway` Gateway's NodePort 30089.

The model key and the upload key are made on first run into `secrets/` (gitignored). The scripts only read them from those files and never print them.

## The daily recap

Two OpenClaw cron jobs in the sandbox build the recap each morning, Europe/Madrid time:

1. At 06:45, a job runs a script that fetches the three feeds and sends each item to the InferencePool for a one-sentence summary. This job doesn't use the agent.
2. At 07:30, a second job prompts the agent. The agent reads the summarized items, writes an overview and a short summary of each feed, and runs a script that renders the page and uploads it through `agent-gateway`.

## Keeping it running

OpenShell suspends a sandbox whose pod dies, and doesn't restart it. The sandbox's supervisor renews a one-hour token, and if the host sleeps or the kind node is paused through a renewal, the supervisor exits and takes the pod with it. `recover.sh` replaces the sandbox, reinstalls the recap toolkit and its cron jobs, and runs the day's recap if the scheduled run was missed. It does nothing when everything is healthy, so it's safe to run every morning before the first job, from cron or any scheduler on the host. The scheduler needs `NEMOCLAW_BIN` set, and a `PATH` that includes `kubectl`, `kind`, `helm`, and `python3`, as in this crontab:

```console
PATH=/usr/local/bin:/usr/bin:/bin
NEMOCLAW_BIN=/path/to/NemoClaw/dist/<os>_<arch>/bin
30 6 * * * /path/to/nemoclaw/recover.sh >> /path/to/nemoclaw/build/recover.log 2>&1
```

## Versions

NGINX Gateway Fabric 2.9.0 with NGINX Open Source, NemoClaw built from its v1 branch (commit `291723b4`), agent-sandbox 1.0.3, Kubernetes 1.37 (kind), cert-manager 1.20.5, the llm-d router 1.0.0, and vLLM 0.34.0 on CPU with Qwen3-0.6B.
