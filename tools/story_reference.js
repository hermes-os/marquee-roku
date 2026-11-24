#!/usr/bin/env node
// Plays Bandersnatch with the reference web player, to check the channel's
// story engine (components/lib/Story.brs) against it.
//
//   node tools/story_reference.js SRC '[["1A","FROSTIES"],["1D","NOW 2"]]'
//   node tools/story_reference.js SRC '[]' SEED
//
// SRC is a checkout of github.com/mohetios/BandersnatchInteractive (MIT): its
// scripts.js is the reference player, run here as it is, under node, with a
// fake page and a fake video clock that plays in 100 ms steps. The picks are
// [choice point id, label] pairs taken in order when their choice point
// opens (a code entry's label is the digits); every other choice point keeps
// its default. With SEED, every choice point is picked by a fixed formula
// instead (the same formula as a seeded walk of the engine), for broad
// comparisons. Prints one JSON line: { path, end, seen, state }, where `end`
// is "exitToPostPlay", "IDNT" (the master's last segment) or "long".
//
// tests/brs/rules/StoryTest.brs pins paths this tool gave.
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const src = process.argv[2];
const picks = JSON.parse(process.argv[3] || '[]');
const seed = process.argv[4] === undefined ? -1 : Number(process.argv[4]);
if (!src) {
  console.error('usage: story_reference.js SRC PICKS_JSON [SEED]');
  process.exit(2);
}

function element() {
  const e = { children: [], style: {}, attrs: {}, textContent: '', innerHTML: '', innerText: '' };
  e.appendChild = c => { e.children.push(c); return c; };
  e.removeChild = c => { e.children.splice(e.children.indexOf(c), 1); };
  Object.defineProperty(e, 'firstChild', { get: () => e.children[0] || null });
  e.setAttribute = (k, v) => { e.attrs[k] = v; };
  e.getAttribute = k => (k in e.attrs ? e.attrs[k] : '');
  e.addEventListener = () => {};
  e.cloneNode = () => element();
  return e;
}
const elements = {};
const video = element();
video.currentTime = 0;
video.play = () => {};
video.pause = () => {};
const storage = {};
const ctx = {
  window: { localStorage: storage, location: { hash: '' } },
  document: {
    getElementById: id => (id === 'video' ? video : (elements[id] = elements[id] || element())),
    createElement: () => element(),
    querySelectorAll: () => [],
  },
  console: { log: () => {} }, setTimeout: () => 0, clearTimeout: () => {},
  location: { hash: '' }, JSON, Object, Math, Number, Date,
};
vm.createContext(ctx);
vm.runInContext('var currentChoiceMoment = null; var SEED = ' + seed + ';', ctx);
for (const f of ['SegmentMap.js', 'bandersnatch.js', 'en.js', 'scripts.js']) {
  const code = fs.readFileSync(path.join(src, f), 'utf8').replace(/^\uFEFF/, '')
    .replace(/^(SegmentMap|bandersnatch|en)=/m, 'var $1=');
  vm.runInContext(code, ctx, { filename: f });
}

const play = vm.runInContext(`(function (picks) {
  var path = [segmentMap.initialSegment];
  var seen = [];
  var queue = picks.slice();
  var shown = null;
  var end = null;
  var next = playNextSegment;
  playNextSegment = function (prev) {
    var r = next(prev);
    path.push(getSegmentId(getCurrentMs()));
    return r;
  };
  playSegment(null);
  for (var steps = 0; ; steps++) {
    if (steps > 400000 || path.length > 400) { end = 'long'; break; }
    var v = document.getElementById('video');
    v.currentTime = Math.round(v.currentTime * 1000 + 100) / 1000;
    ontimeupdate(null);
    if (currentChoiceMoment && currentChoiceMoment !== shown && nextChoice >= 0) {
      shown = currentChoiceMoment;
      var labels = (currentChoiceMoment.choices || []).map(function (c) { return c.text || c.code || c.id; });
      seen.push(currentChoiceMoment.id + ': ' + labels.join(' | ') + ' [' + currentChoiceMoment.defaultChoiceIndex + ']');
      if (SEED >= 0) {
        var k = seen.length - 1;
        choice(((k * k * 31 + k * 17 + SEED * 13) % 101) % currentChoiceMoment.choices.length);
      } else if (queue.length && queue[0][0] === currentChoiceMoment.id) {
        var p = queue[0];
        if (currentChoiceMoment.type === 'scene:cs_bs_phone') {
          queue.shift();
          choice(p[1] === currentChoiceMoment.choices[0].code ? 0 : 1);
        } else if (labels.indexOf(p[1]) >= 0) {
          queue.shift();
          choice(labels.indexOf(p[1]));
        }
      }
    }
    if (!currentChoiceMoment) shown = null;
    var ms = getCurrentMs();
    var seg = currentSegment;
    var exit = (momentsBySegment[seg] || []).some(function (m) {
      return m.type === 'notification:action' && ms >= m.startMs && ms < m.endMs;
    });
    if (exit) { end = 'exitToPostPlay'; break; }
    if (seg === 'IDNT') { end = 'IDNT'; break; }
  }
  var state = {};
  for (var key in ls) if (key.indexOf('persistentState_') === 0) state[key.slice(16)] = JSON.parse(ls[key]);
  return { path: path, end: end, seen: seen, state: state };
})`, ctx);
console.log(JSON.stringify(play(picks)));
