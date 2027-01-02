// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The VPNs of the app on the TV: what goes through which, and the programs that run them. The
// program is the same as the computer's (vpn/, in Go), one per VPN in use: it opens a proxy on
// 127.0.0.1, connects at the first request and disconnects when it is no longer needed. Same rules
// as packages/backend_core/lib/src/vpn.dart.
//
// A route is the list of a channel's targets, from the most specific: `c:` channel, `g:` group,
// `s:` list. The first choice found wins, then "everything else".
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { UserError } = require('./http');
const { code, countryOfVpn } = require('./country');

const MAX_CONFIG = 100000, MAX_VPNS = 20, READY = 8000, CONNECT = 40000;
const HELPER = process.env.PALINSESTRA_VPN_HELPER || path.join(__dirname, 'palinsestra-vpn');

const text = (v, max) => (typeof v === 'string' ? v.slice(0, max) : '');

/** Keeps only what is known of a saved state. */
function cleanVpn(raw) {
  const r = raw && typeof raw === 'object' ? raw : {}, all = (v) => (Array.isArray(v) ? v.filter((x) => x && typeof x === 'object') : []);
  const profiles = all(r.profiles).filter((p) => /^[0-9a-f]{16}$/.test(p.id) && text(p.config, MAX_CONFIG)).slice(0, MAX_VPNS).map((p) => ({
    id: p.id, name: text(p.name, 60) || 'VPN', kind: text(p.kind, 20), endpoint: text(p.endpoint, 200), full: p.full !== false, block: p.block === true,
    country: code(p.country), config: text(p.config, MAX_CONFIG), username: text(p.username, 200), password: text(p.password, 200),
  }));
  const known = (id) => profiles.some((p) => p.id === id);
  const rules = all(r.rules).filter((x) => text(x.target, 500) && (x.vpn === null || known(x.vpn))).map((x) => {
    const rule = { target: x.target, label: text(x.label, 200), vpn: x.vpn };
    if (Array.isArray(x.auto)) rule.auto = x.auto.filter((t) => typeof t === 'string');
    return rule;
  });
  return { on: r.on !== false, auto: r.auto === true, everything: known(r.everything) ? r.everything : null, profiles, rules };
}

/** JSON lines of a program. */
function events(child, each) {
  let rest = '';
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', (chunk) => {
    const lines = (rest + chunk).split('\n');
    rest = lines.pop();
    for (const l of lines) { let m = null; try { m = JSON.parse(l); } catch (e) { /* not for us */ } if (m && typeof m === 'object') each(m); }
  });
}

class Vpn {
  /** `changed()` is called when the state of a connection changes. */
  constructor(changed, helper) {
    this.changed = changed || (() => {});
    this.helper = helper || HELPER;
    this.data = cleanVpn(null);
    this.runners = new Map(); // id → { child, proxy, private, state, problem, … }
    this.testing = new Map(); // id → how many are testing it
    this.closed = false;
  }

  /** Without the program, the VPN is not even offered. */
  get available() { return fs.existsSync(this.helper); }

  close() {
    this.closed = true;
    for (const id of [...this.runners.keys()]) this.stop(id);
  }

  set(data) {
    const before = this.data;
    this.data = data;
    for (const [id] of [...this.runners]) {
      const secret = (d) => { const p = d.profiles.find((x) => x.id === id); return p && JSON.stringify([p.config, p.username, p.password, p.block]); };
      if (secret(before) !== secret(data)) this.stop(id);
    }
    this.sync();
  }

  profile(id) { return this.data.profiles.find((p) => p.id === id) || null; }
  rule(target) { return this.data.rules.find((r) => r.target === target) || null; }
  decided(route) { return this.data.everything !== null || route.some((t) => this.rule(t)); }

  /** VPN chosen for a route, even if they are off now (`null` = normal network). */
  chosen(route) {
    const r = this.reason(route);
    return this.profile(r ? r.vpn : this.data.everything);
  }

  // ------------------------------------------------------------- programs

  wanted(p) {
    return this.testing.has(p.id) || (this.data.on && (this.data.everything === p.id || this.data.rules.some((r) => r.vpn === p.id)));
  }

  sync() {
    if (this.closed) return;
    for (const id of [...this.runners.keys()]) { const p = this.profile(id); if (!p || !this.wanted(p)) this.stop(id); }
    for (const p of this.data.profiles) if (this.wanted(p) && !this.runners.has(p.id)) this.start(p, 0);
  }

  stop(id) {
    const r = this.runners.get(id);
    if (!r) return;
    this.runners.delete(id);
    clearTimeout(r.timer);
    if (r.child) r.child.kill();
    r.ready();
    this.changed();
  }

  start(p, failures) {
    const r = { child: null, proxy: null, private: [], state: 'connecting', problem: null, timer: null, failures };
    // Ready, or with a problem: whoever is waiting moves on in any case.
    r.waiting = new Promise((done) => { r.ready = done; });
    this.runners.set(p.id, r);
    const mine = () => this.runners.get(p.id) === r;
    const fail = (problem) => { r.proxy = null; r.state = 'failed'; r.problem = problem; r.ready(); this.changed(); };
    const child = r.child = this.spawn(p, {});
    let dead = false;
    const gone = (problem) => {
      if (dead || !mine()) return;
      dead = true;
      if (r.state === 'failed') return;
      // Dropped by itself: it restarts, less and less often.
      Object.assign(r, { proxy: null, state: 'down', problem });
      r.ready();
      r.timer = setTimeout(() => { if (mine()) { this.runners.delete(p.id); if (this.wanted(p)) this.start(p, r.failures + 1); } }, 1000 * Math.min(30, 1 << Math.min(5, r.failures)));
      this.changed();
    };
    child.on('error', () => { if (mine()) fail(T('The VPN component does not start', 'Il componente della VPN non parte')); });
    child.on('exit', () => gone(T('The VPN component closed: restarting it', 'Il componente della VPN si è chiuso: lo riavvio')));
    events(child, (m) => {
      if (!mine()) return;
      if (m.event === 'ready') { Object.assign(r, { proxy: m.port, private: m.private || [], state: 'idle', problem: null }); r.ready(); this.changed(); } else if (m.event === 'status') {
        const state = ['idle', 'up', 'down', 'failed'].includes(m.state) ? m.state : m.direct || m.problem ? 'down' : 'connecting';
        if (state === 'up') r.failures = 0;
        if (state !== r.state || (m.problem || null) !== r.problem) { r.state = state; r.problem = m.problem || null; this.changed(); }
      } else if (m.event === 'error') fail(T('VPN not started: ', 'VPN non partita: ') + m.message);
    });
  }

  spawn(p, more) {
    const child = spawn(this.helper, [], { stdio: ['pipe', 'pipe', 'ignore'], env: Object.assign({}, process.env, { PALINSESTRA_LANG: T('en', 'it') }) });
    // If the program does not start the `error` event says so.
    child.stdin.on('error', () => {});
    // Through the input, which stays open: if the service closes, even badly, the tunnel closes
    // too.
    child.stdin.write(JSON.stringify(Object.assign({ config: p.config, username: p.username, password: p.password, block: p.block }, more)) + '\n');
    return child;
  }

  /** Checks a configuration; says what it is. */
  check(p) {
    return new Promise((done, failed) => {
      const child = this.spawn(p, { check: true });
      const end = (work) => { clearTimeout(timer); child.kill(); work(); };
      const timer = setTimeout(() => end(() => failed(new UserError(T('The VPN component does not answer', 'Il componente della VPN non risponde')))), 10000);
      child.on('error', () => end(() => failed(new UserError(T('The VPN component does not start', 'Il componente della VPN non parte')))));
      child.on('close', () => end(() => failed(new UserError(T('The VPN component does not answer', 'Il componente della VPN non risponde')))));
      events(child, (m) => {
        if (m.event === 'checked') end(() => done(m));
        else if (m.event === 'error') end(() => failed(new UserError(T('Invalid configuration: ', 'Configurazione non valida: ') + m.message)));
      });
    });
  }

  // --------------------------------------------------------------- routes

  /**
   * Which way a route goes: `null` = normal network, otherwise `{ id, port,
   * private }` for `open()`. If the VPN is not ready and must block, it throws.
   */
  async via(route) {
    const p = this.data.on ? this.chosen(route) : null;
    return p ? this.tunnel(p) : null;
  }

  async tunnel(p) {
    const r = this.runners.get(p.id);
    if (r) { let timer; await Promise.race([r.waiting, new Promise((done) => { timer = setTimeout(done, READY); })]); clearTimeout(timer); }
    const now = this.runners.get(p.id);
    if (now && now.proxy) return { id: p.id, port: now.proxy, private: now.private };
    if (p.block) throw new UserError(T('The VPN “', 'La VPN «') + p.name + T('” is not ready, and this channel must go through it', '» non è pronta, e questo canale deve passare da lì'));
    return null;
  }

  /** Why a channel cannot start, if its VPN does not connect and it must not go around it. */
  trouble(route) {
    const p = this.data.on ? this.chosen(route) : null, r = p && this.runners.get(p.id);
    if (!p || !p.block || (r && (r.state === 'up' || r.state === 'idle'))) return null;
    return T('The VPN “', 'La VPN «') + p.name + T('” does not connect, and this channel must go through it.', '» non si collega, e questo canale deve passare da lì.');
  }

  /** Connects the VPN and runs `body(via)`, whatever the choices are. */
  async through(id, body) {
    const p = this.profile(id);
    if (!p) throw new UserError(T('This VPN is no longer there', 'Questa VPN non c\'è più'));
    this.testing.set(id, (this.testing.get(id) || 0) + 1);
    try {
      const old = this.runners.get(id);
      // It had not even started: from the beginning.
      if (old && old.state === 'failed' && !old.proxy) this.stop(id);
      this.sync();
      const r = this.runners.get(id);
      await Promise.race([r.waiting, new Promise((done) => setTimeout(done, READY).unref())]);
      if (r.proxy) {
        // It tries again, and says how it goes: what it said before no longer counts.
        if (r.state !== 'up') { Object.assign(r, { state: 'connecting', problem: null }); this.changed(); }
        r.child.stdin.write('{"connect":true}\n');
      }
      for (const limit = Date.now() + CONNECT; r.state !== 'up';) {
        if (this.runners.get(id) !== r || r.state === 'failed' || Date.now() > limit) throw new UserError(r.problem || T('The VPN server does not answer', 'Il server della VPN non risponde'));
        await new Promise((done) => setTimeout(done, 100));
      }
      return await body({ id, port: r.proxy, private: r.private });
    } finally {
      const left = this.testing.get(id) - 1;
      if (left) this.testing.set(id, left); else this.testing.delete(id);
      this.sync();
    }
  }

  // ----------------------------------------------------------------- edits
  // Each one gives the new state, to be saved: whoever saves it then calls set().

  async added(data) {
    const config = text(data.config, MAX_CONFIG + 1);
    if (!config.trim()) throw new UserError(T('Choose the VPN file, or paste its text', 'Scegli il file della VPN, o incolla il suo testo'));
    if (config.length > MAX_CONFIG) throw new UserError(T('Not a VPN configuration file', 'Non è un file di configurazione VPN'));
    if (this.data.profiles.length >= MAX_VPNS) throw new UserError(T('There are already too many VPNs: remove one', 'Ci sono già troppe VPN: togline una'));
    const p = { id: crypto.randomBytes(8).toString('hex'), name: text(data.name, 60).trim() || 'VPN', config, username: text(data.username, 200).trim(), password: text(data.password, 200), block: false };
    const about = await this.check(p);
    if (about.login) throw new UserError(T('This VPN wants a user name and password', 'Questa VPN vuole nome utente e password'));
    Object.assign(p, { kind: about.kind, endpoint: about.endpoint, full: about.full, country: countryOfVpn(p.name, about.endpoint) });
    return cleanVpn(Object.assign({}, this.data, { profiles: this.data.profiles.concat(p) }));
  }

  edited(id, change) {
    if (!this.profile(id)) throw new UserError(T('This VPN is no longer there', 'Questa VPN non c\'è più'));
    return cleanVpn(Object.assign({}, this.data, { profiles: this.data.profiles.map((p) => (p.id === id ? Object.assign({}, p, change) : p)) }));
  }

  removed(id) {
    return cleanVpn(Object.assign({}, this.data, { profiles: this.data.profiles.filter((p) => p.id !== id) }));
  }

  /** `vpn` undefined = goes back to following what contains the target. */
  ruled(target, label, vpn, auto) {
    if (vpn && !this.profile(vpn)) throw new UserError(T('This VPN is no longer there', 'Questa VPN non c\'è più'));
    // A choice made by hand cancels those found automatically inside it.
    const rules = this.data.rules.filter((r) => r.target !== target && (auto || !r.auto || !r.auto.includes(target)));
    if (vpn !== undefined) rules.push(Object.assign({ target, label, vpn }, auto ? { auto } : {}));
    return Object.assign({}, this.data, { rules });
  }

  /**
   * The choice for `route` from its level `at` on. With `only` it means "just this one": with a
   * VPN, the wider choices that use one are dropped; without, the choice made here is removed, and
   * the normal network is imposed only if a wider one would still send it through a VPN.
   */
  picked(route, at, label, vpn, only) {
    const wider = route.slice(at + 1);
    if (only && !vpn && !this.chosen(wider)) return this.ruled(route[at], label, undefined);
    const next = this.ruled(route[at], label, vpn);
    if (only && vpn) next.rules = next.rules.filter((r) => !r.vpn || !wider.includes(r.target));
    return next;
  }

  /** The choice that decides which way a route goes (`null` = the general one). */
  reason(route) {
    for (const t of route) { const r = this.rule(t); if (r) return r; }
    return null;
  }

  /** Closes the connection now: it comes back at the next request. */
  disconnect(id) {
    const r = this.runners.get(id);
    if (r && r.child && r.proxy) r.child.stdin.write('{"connect":false}\n');
  }

  // --------------------------------------------------------------- to show

  stateOf(id) {
    const r = this.runners.get(id);
    return r ? { state: r.state, problem: r.problem } : { state: 'off', problem: null };
  }

  /** For whoever manages from outside: never the configuration, the user or the password. */
  about() {
    return {
      on: this.data.on, auto: this.data.auto, everything: this.data.everything,
      profiles: this.data.profiles.map((p) => Object.assign({ id: p.id, name: p.name, kind: p.kind === 'openvpn' ? 'OpenVPN' : 'WireGuard', country: p.country, block: p.block, login: !!p.username }, this.stateOf(p.id))),
      rules: this.data.rules.map((r) => ({ target: r.target, label: r.label, vpn: r.vpn, auto: !!r.auto })),
    };
  }
}

module.exports = { Vpn, cleanVpn };
