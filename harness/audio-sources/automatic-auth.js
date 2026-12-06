const fs = require('fs');
const vm = require('vm');

const { script } = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
function fixture({ origin = 'https://api.zarz.moe', handler = true } = {}) {
  let listener;
  const posts = [];
  const context = {
    location: { origin },
    window: {
      addEventListener(name, callback) { if (name === 'message') listener = callback; },
      webkit: { messageHandlers: { mornyeInteraction: handler ? { postMessage: value => posts.push(value) } : undefined } },
    },
  };
  vm.runInNewContext(script, context);
  return {
    posts,
    message(data, origin = 'https://challenges.cloudflare.com', source = {}) {
      if (listener) listener({ data, origin, source });
    },
  };
}

const interactive = () => ({ source: 'cloudflare-challenge', event: 'interactiveBegin' });
const good = fixture();
good.message(interactive());
good.message(interactive());
if (good.posts.length !== 1 || good.posts[0] !== 'interaction_required') throw Error('interactiveBegin posts once');

for (const event of ['complete', 'fail', 'other']) {
  const f = fixture();
  f.message({ source: 'cloudflare-challenge', event });
  if (f.posts.length) throw Error(`${event} event ignored`);
}
for (const opts of [
  { origin: 'https://evil.test' },
  { data: { source: 'other', event: 'interactiveBegin' } },
  { data: null },
]) {
  const f = fixture(opts);
  f.message(opts.data === undefined ? interactive() : opts.data,
    opts.origin === 'https://evil.test' ? opts.origin : 'https://challenges.cloudflare.com');
  if (f.posts.length) throw Error(`ignored invalid case: ${JSON.stringify(opts)}`);
}
const wrongLocation = fixture({ origin: 'https://evil.test' });
wrongLocation.message(interactive());
if (wrongLocation.posts.length) throw Error('wrong broker location ignored');
console.log('PASS: interaction observer accepts only the intended challenge and posts once');
