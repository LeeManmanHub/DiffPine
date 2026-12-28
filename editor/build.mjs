/** 将编辑器打包为不依赖网络的 WebView2 脚本，并收集实际随附的依赖许可证。@author liy */
import { build } from 'esbuild';
import { buildIcon } from './icon.mjs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';

const root = dirname(fileURLToPath(import.meta.url));
const output = await build({
  absWorkingDir: root, entryPoints: ['index.js'], outfile: 'dist/merge.js', bundle: true,
  minify: true, format: 'iife', target: 'chrome109', charset: 'utf8', legalComments: 'none',
  metafile: true, banner: { js: '/* DiffPine 合并编辑器 @author liy | See Editor-LICENSES.txt */' }
});

buildIcon(join(root, '..', 'ui', 'diffpine.svg'), join(root, 'dist', 'DiffPine.ico'));

const packages = new Set();
for (const file of Object.keys(output.metafile.inputs)) {
  const pkg = file.match(/^(.*node_modules\/(?:@[^/]+\/)?[^/]+)\//);
  if (pkg) { packages.add(pkg[1]); }
}
const text = path => readFileSync(path, 'utf8').trim();
const notices = [];
for (const entry of [...packages].sort()) {
  const folder = resolve(root, entry);
  const pkg = JSON.parse(text(join(folder, 'package.json')));
  const license = readdirSync(folder).find(name => /^license(\.(txt|md))?$/i.test(name));
  if (!license) { throw Error('缺少许可证 ' + pkg.name); }
  notices.push(pkg.name + ' ' + pkg.version + '\n\n' + text(join(folder, license)));
}
if (!notices.length) { throw Error('未能读取打包依赖清单'); }
writeFileSync(join(root, 'dist', 'Editor-LICENSES.txt'), notices.join('\n\n--------------------\n\n') + '\n', 'utf8');
console.log('Editor bundled offline with ' + notices.length + ' license notices.');
