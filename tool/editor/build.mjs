import { build } from 'esbuild';
import { copyFile, readFile, writeFile } from 'node:fs/promises';

const outdir = '../../lib/src/editor/assets';
const monaco = 'node_modules/monaco-editor';
await build({
  entryPoints: { editor: 'src/editor.ts', 'editor.worker': monaco + '/esm/vs/editor/editor.worker.js' },
  outdir,
  bundle: true,
  minify: true,
  format: 'esm',
  target: 'es2022',
  loader: { '.ttf': 'dataurl' },
  legalComments: 'inline',
});
await copyFile('src/index.html', outdir + '/index.html');
const notices = await Promise.all(
  ['LICENSE', 'ThirdPartyNotices.txt'].map((name) => readFile(monaco + '/' + name, 'utf8')),
);
await writeFile(outdir + '/LICENSE.txt', notices.join('\n\n'));
