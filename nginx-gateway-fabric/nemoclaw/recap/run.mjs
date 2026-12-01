// Recap pipeline entry point for the two OpenClaw cron jobs.
//
//   node run.mjs prepare    fetch the feeds and summarize each item (slow: CPU pool)
//   node run.mjs publish    render digest.json + summaries.json and upload the site
//
// "prepare" runs as a command job before the agent's job, so the agent only has
// to read digest.json, write summaries.json, and run "publish".

import { execFileSync } from 'node:child_process';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const node = (script, ...args) =>
  execFileSync(process.execPath, [`${here}/${script}`, ...args], { cwd: here, stdio: 'inherit' });

const step = process.argv[2];
const started = Date.now();
if (step === 'prepare') {
  node('fetch-feeds.mjs', 'digest.json');
  node('summarize.mjs', 'digest.json');
} else if (step === 'publish') {
  node('render.mjs', 'digest.json', 'summaries.json', 'site');
  node('publish.mjs', 'site');
} else {
  console.error('usage: node run.mjs prepare|publish');
  process.exit(2);
}
console.log(`${step} finished in ${((Date.now() - started) / 1000).toFixed(0)}s`);
