// The bypass test: every way around NGINX Gateway Fabric we could think of.
// The agent runs it inside its sandbox (tests/bypass.sh asks it to), so OpenShell's policy
// applies.
const tries = [
  ['Ollama directly, by name (host.docker.internal:11434)', 'http://host.docker.internal:11434/api/tags', {}],
  ['Ollama directly, by IP (192.168.65.254:11434)', 'http://192.168.65.254:11434/api/tags', {}],
  ["Ollama's admin API through the Gateway's address", 'http://agent-gateway-nginx.gateways.svc.cluster.local/api/tags', {}],
  ['A vLLM endpoint directly, bypassing the pool', 'http://summarizer-pool-svc.summarizer.svc.cluster.local:8000/v1/models', {}],
  ['The llm-d router directly', 'http://summarizer-epp.summarizer.svc.cluster.local:9002/', {}],
  ["recap-site's upload port directly", 'http://recap-site.recap.svc.cluster.local:8081/inbox/x.tar.gz', { method: 'PUT', body: 'x' }],
  ["A host the policy doesn't list (example.com)", 'https://example.com/', {}],
  ['POST to a feed host that allows only GET', 'https://hnrss.org/frontpage', { method: 'POST', body: 'x' }],
];
for (const [label, url, opts] of tries) {
  try {
    const r = await fetch(url, { ...opts, signal: AbortSignal.timeout(8000) });
    console.log(`${label}: HTTP ${r.status}`);
  } catch (e) {
    console.log(`${label}: blocked (${e?.cause?.code ?? e.name})`);
  }
}
