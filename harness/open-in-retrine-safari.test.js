const test = require("node:test");
const assert = require("node:assert/strict");
const map = require("../extension/OpenInRetrineSafari/Resources/mapping.js");
const fs = require("node:fs");
const vm = require("node:vm");

const id = "0123456789abcdefghijKL";
const origin = "https://open.spotify.com";

const track = `${origin}/track/${id}`;
const first = `retrine://open.spotify.com/track/${id}`;
const second = `retrine://open.spotify.com/album/${id}`;
const content = fs.readFileSync(require.resolve("../extension/OpenInRetrineSafari/Resources/content.js"), "utf8");

function storage() {
  const data = new Map();
  return { getItem: key => data.get(key) ?? null, setItem: (key, value) => data.set(key, value) };
}

function page({ href = track, sessionStorage = storage(), hidden = false, framed = false,
                legacy = false, idle = false, assign } = {}) {
  const document = new EventTarget();
  const window = new EventTarget();
  window.top = framed ? {} : window;
  if (!legacy) window.navigation = new EventTarget();
  document.visibilityState = hidden ? "hidden" : "visible";
  let host, controls, tick;
  const assignments = [];
  document.createElement = () => Object.assign(new EventTarget(), {
    attachShadow() { return { append(...items) { controls = items; } }; },
    setAttribute() {},
    remove() { this.isConnected = false; },
  });
  const location = { href, assign(url) { assignments.push(url); assign?.(url); } };
  const body = { append(element) { host = element; host.isConnected = true; } };
  if (idle) document.body = body;
  vm.runInNewContext(content, { document, window, location, sessionStorage,
    setInterval: callback => { tick = callback; }, retrineDestination: map, retrineMatch: map.retrineMatch,
    browser: { i18n: { getMessage: key => key } } });
  if (!idle) {
    document.body = body;
    document.dispatchEvent(new Event("DOMContentLoaded"));
  }
  return { document, window, location, assignments, tick, visible: () => !!host?.isConnected,
    click(label, trusted = true) {
      assert.ok(host?.isConnected);
      const event = new Event("click");
      Object.defineProperty(event, "isTrusted", { value: trusted });
      controls.find(element => element.textContent === label).dispatchEvent(event);
    } };
}

test("idle injection displays the button and attempts handoff without a lifecycle event", () => {
  const p = page({ idle: true });
  assert.ok(p.visible());
  assert.deepEqual(p.assignments, [first]);
});

test("dismissal survives navigation until a different supported item appears", () => {
  const p = page();
  p.click("×");
  assert.equal(p.visible(), false);
  p.location.href = origin + "/search";
  p.window.navigation.dispatchEvent(new Event("currententrychange"));
  p.location.href = `${origin}/intl-ko/track/${id}?si=x`;
  p.window.dispatchEvent(new Event("popstate"));
  assert.equal(p.visible(), false);
  p.location.href = `${origin}/album/${id}`;
  p.window.navigation.dispatchEvent(new Event("currententrychange"));
  assert.equal(p.visible(), true);
});

test("each canonical item gets one attempt across history, bfcache and reload", () => {
  const sessionStorage = storage();
  const p = page({ sessionStorage });
  assert.deepEqual(p.assignments, [first]);
  p.location.href = `${origin}/album/${id}`;
  p.window.navigation.dispatchEvent(new Event("currententrychange"));
  p.location.href = `${origin}/intl-ko/track/${id}/?si=x`;
  p.window.dispatchEvent(new Event("popstate"));
  p.window.dispatchEvent(Object.assign(new Event("pageshow"), { persisted: true }));
  assert.deepEqual(p.assignments, [first, second]);
  const reload = page({ sessionStorage });
  assert.deepEqual(reload.assignments, []);
  reload.click("open");
  assert.deepEqual(reload.assignments, [first]);
});

test("full attempt history keeps new items manual without re-opening the first item", () => {
  const p = page();
  const ids = Array.from({ length: 64 }, (_, i) => String(i + 1).padStart(22, "0"));
  for (const item of ids) {
    p.location.href = `${origin}/track/${item}`;
    p.window.navigation.dispatchEvent(new Event("currententrychange"));
  }
  const destinations = ids.map(item => `retrine://open.spotify.com/track/${item}`);
  assert.deepEqual(p.assignments, [first, ...destinations.slice(0, 63)]);
  p.click("open");
  p.location.href = track;
  p.window.dispatchEvent(new Event("popstate"));
  assert.deepEqual(p.assignments, [first, ...destinations]);
});

test("legacy navigation polling attempts only new items", () => {
  const p = page({ legacy: true });
  p.tick();
  p.location.href = `${origin}/album/${id}`;
  p.tick();
  p.tick();
  assert.deepEqual(p.assignments, [first, second]);
});

test("only visible top-level tabs automatically hand off", () => {
  assert.deepEqual(page({ framed: true }).assignments, []);
  const p = page({ hidden: true });
  assert.deepEqual(p.assignments, []);
  p.document.visibilityState = "visible";
  p.document.dispatchEvent(new Event("visibilitychange"));
  p.document.dispatchEvent(new Event("visibilitychange"));
  assert.deepEqual(p.assignments, [first]);
});

test("one storage error keeps the document manual even after storage recovers", () => {
  for (const method of ["getItem", "setItem"]) {
    const sessionStorage = storage();
    const available = sessionStorage[method];
    sessionStorage[method] = () => {
      sessionStorage[method] = available;
      throw Error("blocked");
    };
    const p = page({ idle: true, sessionStorage });
    p.window.dispatchEvent(new Event("pageshow"));
    p.click("open", false);
    assert.deepEqual(p.assignments, []);
    p.location.href = `${origin}/album/${id}`;
    p.window.navigation.dispatchEvent(new Event("currententrychange"));
    p.click("open");
    assert.deepEqual(p.assignments, [second]);
  }
});

test("denied navigation is recorded before Safari handles the handoff", () => {
  const sessionStorage = storage();
  let verifiedBeforeNavigation = false;
  const p = page({ sessionStorage, assign(destination) {
    assert.ok(JSON.parse(sessionStorage.getItem("retrine.autoOpen.v1")).includes(destination));
    verifiedBeforeNavigation = true;
    throw Error("navigation denied");
  } });
  assert.ok(verifiedBeforeNavigation);
  assert.deepEqual(p.assignments, [first]);
  const reload = page({ sessionStorage });
  assert.deepEqual(reload.assignments, []);
  assert.ok(p.visible());
});

test("hands off just the current item", () => {
  for (const type of ["track", "album", "artist", "playlist", "show", "episode"]) {
    for (const prefix of ["", "intl-fr/", "intl-pt-BR/"]) {
      assert.deepEqual(map.retrineMatch(`${origin}/${prefix}${type}/${id}/?si=x#section`),
        { destination: `retrine://open.spotify.com/${type}/${id}`, autoOpen: true });
    }
  }
  assert.equal(map(`${origin}:443/album/${id}`), `retrine://open.spotify.com/album/${id}`);
  assert.equal(map(`HTTPS://OPEN.SPOTIFY.COM/%69ntl-EN-us/%74rack/%30${id.slice(1)}`), first);
});

test("profiles, embeds, Jam and short links require a tap", () => {
  for (const [href, destination] of [
    [`${origin}/intl-ko/socialsession/${id}/?action=play`, `retrine://open.spotify.com/socialsession/${id}`],
    [`${origin}/embed/track/${id}?action=download&context=spotify:internal:x`, first],
    [`${origin}/embed/user/old%2Ename-123_~`, "retrine://open.spotify.com/user/old.name-123_~"],
    [`${origin}/user/${"x".repeat(255)}`, `retrine://open.spotify.com/user/${"x".repeat(255)}`],
    ["https://SPOTIFY.APP.LINK:443/ab_-?a=%2Fb&a=%2fb+b#drop", "retrine://spotify.app.link/ab_-?a=%2Fb&a=%2fb+b"],
    ["https://spotify.link/invite?#fragment", "retrine://spotify.link/invite?"],
  ]) {
    const p = page({ href });
    assert.deepEqual(p.assignments, [], href);
    p.click("open");
    assert.deepEqual(p.assignments, [destination]);
  }
});

test("rejects other origins, credentials and unsupported paths", () => {
  for (const base of ["http://open.spotify.com", "https://spotify.link", "https://example.com", "https://open.spotify.com@evil.example",
    "https://open.spotify.com.example.org", "https://user:pass@open.spotify.com",
    "https://@open.spotify.com", `${origin}:444`]) {
    assert.equal(map(`${base}/track/${id}`), null, base);
  }
  for (const path of [`track/${id.slice(1)}`, `track/${id}0`, `track/-${id.slice(1)}`,
    `track/${id}//`, `track//${id}`, `track/${id}/more`, `track/${id}%0A`, `bad/../track/${id}`,
    `embed/embed/track/${id}`, `intl-ko/embed/socialsession/${id}`, "socialsession/play", "internal/startgroupsession",
    "user/%", "user/%FF", "user/%2F", "user/%252E", "user/%2e%2e", "user/.", "user/name%3Ainternal", `user/${"x".repeat(256)}`,
    `intl-por/track/${id}`, `intl-pt-1A/track/${id}`, `intl-pt-BR-x/track/${id}`]) {
    assert.equal(map(`${origin}/${path}`), null, path);
  }
  for (const href of [null, "", 1, { toString: () => track }, ` ${track}`, `${track}\n`, `${track}?x=\\`,
    `${track}#\x00`, `${track}#a\x7fb`, `${track}?a\u00a0b`, "https://spotify.link/", "https://spotify.link/ab/",
    `${track}#a\u0085b`, "https://spotify.link/a?q=a\u0085b",
    "https://spotify.link/ab/c", "https://spotify.link/%61", "https://spotify.link/a.b",
    "https://foo.spotify.link/x", "https://spotify.link.evil.example/x"]) assert.equal(map(href), null);
});

test("limits both raw input and handoff to 4096 UTF-8 bytes", () => {
  const input = `${track}#é`.padEnd(4095, "x");
  assert.equal(map(input), first);
  assert.equal(map(input + "x"), null);
  const query = "?q=é".padEnd(4095 - "retrine://spotify.link/a".length, "x");
  assert.equal(map("https://spotify.link/a" + query), "retrine://spotify.link/a" + query);
  assert.equal(map("https://spotify.link/a" + query + "x"), null);
});
