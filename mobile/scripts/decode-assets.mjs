import { readFileSync, writeFileSync } from 'node:fs';
// Icons/splash are stored as base64 text so they can be pushed through
// text-only tooling; decode them to the PNGs @capacitor/assets expects.
for (const name of ['icon-1024', 'splash-2732']) {
  const b64 = readFileSync(new URL(`../resources/${name}.png.b64`, import.meta.url), 'utf8');
  const out = name.startsWith('icon') ? 'icon.png' : 'splash.png';
  writeFileSync(new URL(`../resources/${out}`, import.meta.url), Buffer.from(b64, 'base64'));
  console.log('wrote resources/' + out);
}
