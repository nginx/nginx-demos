// Add a one-sentence summary to every item in the digest, using the summarizer
// InferencePool behind NGF (vLLM on CPU, Qwen3-0.6B).
//
//   node summarize.mjs <digest.json>        (rewrites the file in place)
//
// Requests go out a few at a time; NGF asks the llm-d router which vLLM pod
// takes each one. The key is an OpenShell placeholder from the environment
// (NEMOCLAW_INFERENCE_SUMMARIZER_P..._KEY; NemoClaw shortens provider names);
// the sandbox supervisor swaps in the real key on the way out, so this script
// never holds it.
// A failed item keeps its excerpt and gets no summary; the recap still renders.

import { readFile, writeFile } from 'node:fs/promises';

const POOL = process.env.RECAP_POOL_URL ?? 'http://agent-gateway-nginx.gateways.svc.cluster.local:8000/v1/chat/completions';
// Two CPU-bound vLLM replicas: two requests in flight keeps both busy.
const CONCURRENCY = 2;
const TIMEOUT_MS = 180000;
const EXCERPT_CHARS = 600;

const keyVar = Object.keys(process.env).find((k) => /^NEMOCLAW_INFERENCE_SUMMARIZER_P.*_KEY$/.test(k));
const KEY = keyVar ? process.env[keyVar] : 'unused';

const SYSTEM =
  'You summarize one news item for a daily digest. Reply with one plain sentence of at most 30 words, ' +
  'based only on the title and excerpt. No markdown, no links, no preamble.';

async function summarize(item) {
  const response = await fetch(POOL, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${KEY}` },
    body: JSON.stringify({
      model: 'summarizer',
      messages: [
        { role: 'system', content: SYSTEM },
        { role: 'user', content: `Title: ${item.title.slice(0, 300)}\nExcerpt: ${(item.excerpt || '(none)').slice(0, EXCERPT_CHARS)}` },
      ],
      max_tokens: 80,
      temperature: 0.2,
      chat_template_kwargs: { enable_thinking: false },
    }),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  const data = await response.json();
  return String(data.choices?.[0]?.message?.content ?? '').replace(/\s+/g, ' ').trim().slice(0, 400);
}

const path = process.argv[2];
if (!path) {
  console.error('usage: node summarize.mjs <digest.json>');
  process.exit(2);
}
if (!keyVar) console.error('warning: no NEMOCLAW_INFERENCE_SUMMARIZER_P*_KEY in the environment');
const digest = JSON.parse(await readFile(path, 'utf8'));
const queue = digest.feeds.filter((f) => f.ok).flatMap((f) => f.items);
let done = 0;
let failed = 0;
const started = Date.now();

async function worker() {
  for (let item = queue.shift(); item; item = queue.shift()) {
    try {
      item.summary = await summarize(item);
      done++;
    } catch (err) {
      failed++;
      console.error(`summary failed for "${item.title}": ${err?.cause?.code ?? err.message}`);
    }
  }
}

await Promise.all(Array.from({ length: CONCURRENCY }, worker));
digest.summarizedAt = new Date().toISOString();
await writeFile(path, JSON.stringify(digest, null, 1));
console.log(`summarized ${done} items (${failed} failed) in ${((Date.now() - started) / 1000).toFixed(1)}s`);
