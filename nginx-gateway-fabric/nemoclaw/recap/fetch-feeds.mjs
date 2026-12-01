// Fetch the recap's RSS/Atom feeds and write a compact JSON digest.
//
//   node fetch-feeds.mjs <out.json>
//
// Runs inside the OpenClaw sandbox (Node, no dependencies). OpenShell's policy
// allows node GET requests to the feed hosts only. The model never parses XML.

import { readFile, writeFile } from 'node:fs/promises';

const MAX_ITEMS = 8;
const EXCERPT_CHARS = 280;
const FETCH_TIMEOUT_MS = 15000;
const ATTEMPTS = 2;

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };

function decode(text) {
  return text
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&([a-z]+);/gi, (m, name) => ENTITIES[name.toLowerCase()] ?? m);
}

function plain(html) {
  return decode(decode(html).replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
}

function tag(block, name) {
  const match = block.match(new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)</${name}>`, 'i'));
  return match ? match[1] : null;
}

function atomLink(block) {
  const match = block.match(/<link\b[^>]*href="([^"]+)"[^>]*\/?>/i);
  return match ? match[1] : null;
}

function parse(xml) {
  const blocks = xml.match(/<item\b[\s\S]*?<\/item>/gi) ?? xml.match(/<entry\b[\s\S]*?<\/entry>/gi) ?? [];
  return blocks.slice(0, MAX_ITEMS).map((block) => {
    const body = tag(block, 'description') ?? tag(block, 'summary') ?? tag(block, 'content') ?? '';
    const excerpt = plain(body);
    const date = tag(block, 'pubDate') ?? tag(block, 'published') ?? tag(block, 'updated') ?? tag(block, 'dc:date');
    const parsed = date ? new Date(plain(date)) : null;
    return {
      title: plain(tag(block, 'title') ?? '(untitled)'),
      link: plain(tag(block, 'link') ?? '') || atomLink(block) || '',
      published: parsed && !Number.isNaN(parsed.getTime()) ? parsed.toISOString() : null,
      excerpt: excerpt.length > EXCERPT_CHARS ? `${excerpt.slice(0, EXCERPT_CHARS).trimEnd()}…` : excerpt,
    };
  });
}

async function fetchFeed(feed) {
  let error = '';
  for (let attempt = 1; attempt <= ATTEMPTS; attempt++) {
    try {
      const response = await fetch(feed.url, { signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
      if (response.ok) return { ...feed, ok: true, items: parse(await response.text()) };
      error = `HTTP ${response.status}`;
    } catch (err) {
      error = err?.cause?.code ?? (err instanceof Error ? err.message : String(err));
    }
  }
  return { ...feed, ok: false, error, items: [] };
}

const out = process.argv[2];
if (!out) {
  console.error('usage: node fetch-feeds.mjs <out.json>');
  process.exit(2);
}
const feeds = JSON.parse(await readFile(new URL('./feeds.json', import.meta.url), 'utf8'));
const digests = await Promise.all(feeds.map(fetchFeed));
await writeFile(out, JSON.stringify({ generatedAt: new Date().toISOString(), feeds: digests }, null, 1));
for (const d of digests) console.log(`${d.name}: ${d.ok ? `${d.items.length} items` : `FAILED (${d.error})`}`);
