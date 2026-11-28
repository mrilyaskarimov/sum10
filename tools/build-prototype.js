// Inlines engine.js and levels.json into prototype/template.html -> prototype/index.html
// Run: node tools/build-prototype.js   (from the sum10 folder)
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..');
const engine = fs.readFileSync(path.join(root, 'engine.js'), 'utf8');
const cfg = JSON.stringify(JSON.parse(fs.readFileSync(path.join(root, 'levels.json'), 'utf8')));
let html = fs.readFileSync(path.join(root, 'prototype', 'template.html'), 'utf8');
html = html.replace('/*ENGINE*/', () => engine).replace('/*CONFIG*/', () => cfg);
fs.writeFileSync(path.join(root, 'prototype', 'index.html'), html);
console.log('wrote prototype/index.html', html.length, 'bytes');
