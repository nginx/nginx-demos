// Render the daily recap site from the digest plus the agent's summaries.
//
//   node render.mjs <digest.json> <summaries.json> <out-dir>
//
// The agent only writes summaries.json; every link and title on the page comes
// from the digest, and all text is HTML-escaped, so the page cannot carry
// model-invented URLs or markup. Item summaries come from the summarizer pool.

import { mkdir, readFile, writeFile } from 'node:fs/promises';

const [digestPath, summariesPath, outDir] = process.argv.slice(2);
if (!digestPath || !summariesPath || !outDir) {
  console.error('usage: node render.mjs <digest.json> <summaries.json> <out-dir>');
  process.exit(2);
}

const escape = (text) =>
  String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const safeUrl = (url) => (/^https?:\/\//i.test(url) ? escape(url) : '#');
const day = (iso) => (iso ? iso.slice(0, 10) : '');

const digest = JSON.parse(await readFile(digestPath, 'utf8'));
const summaries = JSON.parse(await readFile(summariesPath, 'utf8'));
if (typeof summaries.overview !== 'string' || !Array.isArray(summaries.feeds)) {
  console.error('summaries.json must have a string "overview" and an array "feeds"');
  process.exit(1);
}
for (const f of summaries.feeds) {
  if (typeof f?.name !== 'string' || typeof f?.summary !== 'string') {
    console.error('each entry in summaries.feeds needs a string "name" and "summary"');
    process.exit(1);
  }
}

const summaryFor = (name) => summaries.feeds.find((f) => f.name === name);

function feedSection(feed) {
  if (!feed.ok) {
    return `<section><h2>${escape(feed.name)}</h2><p class="muted">Feed unavailable today (${escape(feed.error ?? 'error')}).</p></section>`;
  }
  const summary = summaryFor(feed.name);
  const highlights = new Set((summary?.highlights ?? []).filter((n) => Number.isInteger(n)));
  const items = feed.items
    .map((item, index) => {
      const star = highlights.has(index + 1) ? '<span class="star" title="Highlight">★</span> ' : '';
      const blurb = item.summary ? `<br><span class="blurb">${escape(item.summary)}</span>` : '';
      return `<li>${star}<a href="${safeUrl(item.link)}">${escape(item.title)}</a> <span class="muted">${escape(day(item.published))}</span>${blurb}</li>`;
    })
    .join('\n');
  return `<section>
<h2>${escape(feed.name)}</h2>
${summary?.summary ? `<p>${escape(summary.summary)}</p>` : ''}
<ul>
${items}
</ul>
</section>`;
}

const date = day(digest.generatedAt);
const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Daily recap — ${escape(date)}</title>
<style>
  body { font-family: system-ui, sans-serif; max-width: 46rem; margin: 2rem auto; padding: 0 1rem; line-height: 1.5; color: #1a1a1a; }
  header { border-bottom: 2px solid #009639; margin-bottom: 1.5rem; }
  h1 { margin-bottom: 0.25rem; }
  h2 { color: #009639; margin-top: 2rem; }
  ul { padding-left: 1.2rem; }
  li { margin: 0.5rem 0; }
  a { color: #0b5394; }
  .muted { color: #666; font-size: 0.9em; }
  .blurb { color: #333; font-size: 0.92em; }
  .star { color: #d4a017; }
  footer { margin-top: 3rem; border-top: 1px solid #ddd; padding-top: 0.75rem; }
</style>
</head>
<body>
<header>
<h1>Daily recap</h1>
<p class="muted">${escape(date)} · Written by an OpenClaw agent in a NemoClaw sandbox · Models behind NGINX Gateway Fabric · Served by NGINX</p>
</header>
<p>${escape(summaries.overview)}</p>
${digest.feeds.map(feedSection).join('\n')}
<footer class="muted">Generated ${escape(digest.generatedAt)} · Overview by qwen3.6 on Ollama, item summaries by Qwen3-0.6B on a vLLM InferencePool · <a href="/build.txt">build info</a></footer>
</body>
</html>
`;

await mkdir(outDir, { recursive: true });
await writeFile(`${outDir}/index.html`, html);
console.log(`rendered ${outDir}/index.html (${html.length} bytes)`);
