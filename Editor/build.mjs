import { build } from 'esbuild';
import { readFile, writeFile } from 'node:fs/promises';
const result = await build({ entryPoints: ['editor.js'], bundle: true, write: false, minify: true, target: ['safari16'], format: 'iife', legalComments: 'inline' });
const template = await readFile('template.html', 'utf8');
const code = result.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
await writeFile('../Sources/MarkNote/Resources/editor.html', template.replace('/* EDITOR_BUNDLE */', () => code));
console.log('Built offline editor: ' + Math.round(code.length / 1024) + ' KB');

const jsonBundle = await build({ entryPoints: ['json-tool.js'], bundle: true, write: false, minify: true, target: ['safari16'], format: 'iife', legalComments: 'inline' });
const jsonTemplate = await readFile('json-template.html', 'utf8');
await writeFile('../Sources/MarkNote/Resources/json-tool.html', jsonTemplate.replace('/* JSON_BUNDLE */', () => jsonBundle.outputFiles[0].text.replace(/<\/script/gi, '<\\/script')));
console.log('Built offline JSON tool');

const lock = JSON.parse(await readFile('package-lock.json', 'utf8'));
let notices = 'MarkNote editor third-party notices\n\n';
for (const [location, info] of Object.entries(lock.packages)) {
  if (!location.startsWith('node_modules/') || info.dev || info.optional) continue;
  const name = location.split('node_modules/').at(-1);
  for (const filename of ['LICENSE', 'LICENSE.md', 'LICENSE.txt', 'license', 'license.md']) {
    try {
      const text = await readFile(location + '/' + filename, 'utf8');
      notices += name + ' ' + info.version + '\n' + text + '\n\n';
      break;
    } catch {}
  }
}
await writeFile('../Sources/MarkNote/Resources/THIRD_PARTY_NOTICES.txt', notices);

const flowBundle = await build({entryPoints:['workspace-flow.js'],bundle:true,write:false,minify:true,target:['safari16'],format:'iife'});
const flowTemplate = await readFile('flow-template.html','utf8');
await writeFile('../Sources/MarkNote/Resources/flow-tool.html',flowTemplate.replace('/* FLOW_BUNDLE */',()=>flowBundle.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')));
