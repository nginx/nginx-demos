// Package the rendered site and upload it to recap-site through NGF.
//
//   node publish.mjs <site-dir>
//
// PUTs one gzipped tarball to agent-gateway /inbox/<name>.tar.gz with the
// upload key; recap-site's deployer validates it and swaps it live.

import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';

const UPLOAD = process.env.RECAP_UPLOAD_URL ?? 'http://agent-gateway-nginx.gateways.svc.cluster.local/inbox';
const KEY_FILE = process.env.RECAP_UPLOAD_KEY_FILE ?? new URL('./upload-key', import.meta.url).pathname;

const siteDir = process.argv[2];
if (!siteDir) {
  console.error('usage: node publish.mjs <site-dir>');
  process.exit(2);
}

const key = (await readFile(KEY_FILE, 'utf8')).trim();
const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
const name = `recap-${stamp}.tar.gz`;
const tarball = execFileSync('tar', ['-czf', '-', '-C', siteDir, '.'], { maxBuffer: 32 * 1024 * 1024 });

const response = await fetch(`${UPLOAD}/${name}`, {
  method: 'PUT',
  headers: { 'content-type': 'application/gzip', 'x-upload-key': key },
  body: tarball,
  signal: AbortSignal.timeout(60000),
});
if (response.status !== 201 && response.status !== 204) {
  console.error(`upload failed: HTTP ${response.status} ${(await response.text()).slice(0, 200)}`);
  process.exit(1);
}
console.log(`uploaded ${name} (${tarball.length} bytes); recap-site publishes it within seconds`);
