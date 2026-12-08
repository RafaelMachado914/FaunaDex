import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {rarity} from '../public/social-rules.js';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('1.7.4: every rarity and type has a dedicated color pair and selected cards preserve colors',()=>{const css=read('public/style.css');for(const k of ['type-terra','type-agua','type-ar','type-hibrido','rarity-comum','rarity-incomum','rarity-raro','rarity-epico','rarity-lendario','rarity-indefinida'])assert.match(css,new RegExp('\\.'+k+'\\{--badge-bg:#[0-9a-f]{6};--badge-ink:#[0-9a-f]{6}'));assert.match(css,/animal-row\.selected \.rarity-tag\{color:var\(--badge-ink/);for(let p=1;p<=50;p++)assert.ok(css.includes('.rarity-'+rarity(p)+'{--badge-bg:'));});
test('1.7.4: profile statistics use monochrome SVGs',()=>{const ui=read('public/social-ui.js');assert.match(ui,/class="stat-icon"/);assert.match(ui,/stroke="currentColor"/);for(const label of ['Espécies','Batalhas','Vitórias','Derrotas','Taxa de vitória','Amizades','Conquistas'])assert.ok(ui.includes("'"+label+"':"));});
