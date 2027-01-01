// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Protected channels: reads how the source says to ask for the licence (the properties of Kodi's
// InputStream Adaptive) and prepares the request for its server. Nothing is decrypted here: it is
// the TV's official module (EME) that asks for the licence and uses it, for the service it is a
// closed block. Same rules as packages/library_core/lib/src/drm.dart and
// packages/stream_core/lib/src/drm_license.dart.
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const { UserError } = require('./http');

const SYSTEMS = { 'com.widevine.alpha': 'Widevine', 'com.microsoft.playready': 'PlayReady', 'org.w3.clearkey': 'ClearKey', 'com.apple.fps': 'FairPlay' };
const CLEARKEY = 'org.w3.clearkey', FAIRPLAY = 'com.apple.fps';

/** From `com.widevine.alpha`, `widevine`, `clearkey`…; `null` if unknown. */
function systemOf(name) {
  const n = String(name).toLowerCase();
  if (n.includes('widevine')) return 'com.widevine.alpha';
  if (n.includes('playready')) return 'com.microsoft.playready';
  if (n.includes('clearkey')) return CLEARKEY;
  return n.includes('fairplay') || n.startsWith('com.apple.fps') ? FAIRPLAY : null;
}

const filled = (s) => (typeof s === 'string' && s.trim() ? s.trim() : undefined);

/** `Name=value&…` with the values encoded as in addresses. */
function headersOf(text) {
  const out = {};
  for (const part of (text || '').split('&')) {
    const eq = part.indexOf('=');
    if (eq <= 0) continue;
    let value = part.slice(eq + 1);
    try { value = decodeURIComponent(value.replace(/\+/g, ' ')); } catch (e) { /* as it is */ }
    // A line break would split the request.
    out[part.slice(0, eq).trim()] = value.replace(/[\r\n]+/g, ' ');
  }
  return out;
}

/** Headers of several origins, the last one wins whatever the capitals. */
function mergeHeaders(...all) {
  const out = {};
  for (const headers of all) for (const k of Object.keys(headers || {})) {
    for (const old of Object.keys(out)) if (old.toLowerCase() === k.toLowerCase()) delete out[old];
    out[k] = headers[k];
  }
  return out;
}

/** Splits on `|` into at most `max` parts. */
function split(text, max) {
  const parts = text.split('|');
  return parts.length <= max ? parts : parts.slice(0, max - 1).concat(parts.slice(max - 1).join('|'));
}

// ------------------------------------------------------------ published keys

function hexKeys(raw) {
  const out = {}, clean = (s) => String(s).trim().toLowerCase().replace(/-/g, ''), good = (s) => /^[0-9a-f]{32}$/.test(s);
  for (const k of Object.keys(raw)) if (good(clean(k)) && good(clean(raw[k]))) out[clean(k)] = clean(raw[k]);
  return out;
}

/** ClearKey keys written out: `kid:key,…`, JSON, JSON Web Key Set or `data:` with the same JSON. */
function keysOf(text) {
  let t = (text || '').trim();
  const data = /^data:([^,]*),([^]*)$/i.exec(t);
  try {
    if (data) t = (/;base64/i.test(data[1]) ? Buffer.from(data[2], 'base64').toString('utf8') : decodeURIComponent(data[2])).trim();
    if (t[0] === '{') {
      const json = JSON.parse(t);
      if (!Array.isArray(json.keys)) return hexKeys(json);
      const out = {}, hex = (s) => Buffer.from(String(s), 'base64').toString('hex');
      for (const k of json.keys) if (k) out[hex(k.kid)] = hex(k.k);
      return hexKeys(out);
    }
  } catch (e) { return {}; }
  const pairs = {};
  for (const pair of t.split(',')) { const p = pair.split(':'); if (p.length === 2) pairs[p[0]] = p[1]; }
  return hexKeys(pairs);
}

// -------------------------------------------------- instructions of the source

/** Address (or keys, for ClearKey) and headers. */
function access(system, where, headers) {
  const keys = system === CLEARKEY ? keysOf(where) : {};
  return { system, url: Object.keys(keys).length ? undefined : filled(where), headers: headersOf(headers), keys, wrap: [], unwrap: [] };
}

/** Old placeholders (`b{SSM}`) into the new ones (`{CHA-B64}`). */
function modernBody(text) {
  let t = text;
  if (!t.includes('{') && t.includes('%')) try { t = decodeURIComponent(t); } catch (e) { /* it was not encoded */ }
  return t.replace(/([RbBDH])\{(SSM|SID|KID|PSSH)\}/g, (all, how, what) => '{' + (what === 'SSM' ? 'CHA' : what) + '-' + ({ b: 'B64', B: 'B64U', D: 'DEC', H: 'HEX' }[how] || (what === 'KID' ? 'UUID' : 'RAW')) + '}');
}

function modernResponse(text) {
  const t = text.trim();
  // The second name, after `;`, is the HDCP limit: the DRM module enforces it.
  const path = (skip) => filled(t.slice(skip).split(';')[0]);
  if (t === 'B') return [['base64']];
  if (t === 'HB') return [['http']];
  if (t.startsWith('JB')) return [['json', 'base64'], path(2)];
  if (t.startsWith('BJ')) return [['base64', 'json'], path(2)];
  return t.startsWith('J') ? [['json'], path(1)] : [[]];
}

/** `[address]|[headers]|[body]|[response]` (Kodi up to 21). */
function fromLicenseKey(system, text, certificate) {
  const keys = system === CLEARKEY ? keysOf(text) : {};
  if (Object.keys(keys).length) return { system, headers: {}, keys, wrap: [], unwrap: [] };
  const parts = split(text, 4), at = (i) => parts[i] || '';
  const body = modernBody(at(2)), [unwrap, path] = modernResponse(at(3));
  return Object.assign(access(system, parts[0].split('B{SSM}').join('{CHA-B64U}').split('{HASH}').join('{CHA-MD5}'), at(1)), {
    // `R{SSM}` alone is the normal behaviour.
    body: !body || body === '{CHA-RAW}' ? undefined : body, unwrap, path, certificate: filled(certificate),
  });
}

/** A system inside `inputstream.adaptive.drm` (Kodi 22). */
function fromProperty(system, json) {
  const l = (json && json.license) || {}, text = (k) => filled(l[k]);
  const steps = (k) => (text(k) || '').split(',').map((s) => s.trim().toLowerCase()).filter((s) => s && s !== 'none');
  const out = access(system, text('server_url') || '', text('req_headers') || '');
  if (out.url) out.url += text('req_params') || '';
  if (system === CLEARKEY && l.keyids && typeof l.keyids === 'object') out.keys = hexKeys(l.keyids);
  return Object.assign(out, {
    body: text('req_data') && Buffer.from(text('req_data'), 'base64').toString('utf8'), wrap: steps('wrapper'), unwrap: steps('unwrapper'),
    path: l.unwrapper_params ? filled(l.unwrapper_params.path_data) : undefined, get: l.use_http_get_request === true,
    certificate: text('server_certificate'), priority: Number.isInteger(json.priority) && json.priority > 0 ? json.priority : 100,
  });
}

function configsOf(props) {
  const nothing = { configs: [] }, unknown = (name) => ({ configs: [], unknown: name });
  if (props.drm) {
    let json;
    try { json = JSON.parse(props.drm); } catch (e) { return unknown(T('unreadable data', 'dati non leggibili')); }
    const out = { configs: [] };
    for (const name of Object.keys(json || {})) {
      if (name === 'none') continue;
      const system = systemOf(name);
      if (system) out.configs.push(fromProperty(system, json[name] || {})); else out.unknown = name;
    }
    return out;
  }
  if (props.drm_legacy) {
    const parts = split(props.drm_legacy, 3), name = parts[0].trim(), system = systemOf(name);
    if (!name || name === 'none') return nothing;
    return system ? { configs: [access(system, parts[1] || '', parts[2] || '')] } : unknown(name);
  }
  const type = (props.license_type || '').trim(), key = (props.license_key || '').trim();
  if (type.toLowerCase() === 'none' || (!type && !key)) return nothing;
  // Without a type: keys written out = ClearKey, otherwise Widevine (the most common).
  const system = type ? systemOf(type) : Object.keys(keysOf(key)).length ? CLEARKEY : 'com.widevine.alpha';
  return system ? { configs: [fromLicenseKey(system, key, props.server_certificate)] } : unknown(type);
}

/** `dash`, `hls`, `smooth` or `null`, from a name or a type. */
function manifestOf(type) {
  const t = (type || '').toLowerCase();
  if (t.includes('dash') || t === 'mpd') return 'dash';
  if (t.includes('mpegurl') || t === 'hls') return 'hls';
  return t.includes('sstr') || t.includes('ms-sstr') || t === 'ism' ? 'smooth' : null;
}

/**
 * What the `#KODIPROP` lines of a channel say: `{ manifest, drm, manifestHeaders, streamHeaders }`.
 * `drm` is `null` for a channel in clear, HLS with AES-128 included, which is not a DRM.
 */
function propertiesOf(lines) {
  const props = {};
  for (const [key, value] of lines) {
    const k = key.toLowerCase();
    // Some playlists still write the old component's name.
    for (const prefix of ['inputstream.adaptive.', 'inputstreamaddon.']) if (k.startsWith(prefix) && value) props[k.slice(prefix.length)] = value;
    if (k === 'mimetype' && value) props.mimetype = value;
  }
  const { configs, unknown } = configsOf(props), common = headersOf(props.common_headers);
  configs.forEach((c, i) => { c.at = i; });
  configs.sort((a, b) => (a.priority || 100) - (b.priority || 100) || a.at - b.at);
  return {
    manifest: manifestOf(props.manifest_type || props.mimetype),
    drm: configs.length || unknown ? { configs, unknown } : null,
    manifestHeaders: mergeHeaders(common, headersOf(props.manifest_headers)),
    streamHeaders: mergeHeaders(common, headersOf(props.stream_headers)),
  };
}

/** Instructions for the system the page is asking with; `null` if the source does not have them. */
function configFor(drm, name) {
  const system = systemOf(name || ''), all = drm ? drm.configs : [];
  return all.find((c) => c.system === system) || (!all.length && system ? access(system, '', '') : null);
}

/** From the WorldLiveTV component's answer: `{ system, license_key }`. */
function fromResolver(found) {
  if (!found) return null;
  const system = systemOf(found.system);
  return system ? { configs: [fromLicenseKey(system, found.license_key || '')] } : { configs: [], unknown: String(found.system || 'DRM') };
}

/** Why this TV can never open a protection; `null` if it is worth trying. */
function impossible(drm) {
  if (drm.configs.some((c) => c.system !== FAIRPLAY)) return null;
  return drm.configs.length
    ? T('It is protected with FairPlay, which exists only on Apple devices', 'È protetto con FairPlay, che esiste solo sui dispositivi Apple')
    : T('It is protected with a system this TV does not have (', 'È protetto con un sistema che questa TV non ha (') + drm.unknown + ')';
}

// What a page needs to know: the licence servers stay here, they may have credentials in the address.
function forPage(drm) {
  const usable = drm.configs.filter((c) => c.system !== FAIRPLAY), out = { systems: usable.map((c) => c.system), servers: [], keys: {}, certificates: {} };
  for (const c of usable) {
    if (c.url) out.servers.push(c.system);
    Object.assign(out.keys, c.keys);
    if (c.certificate) out.certificates[c.system] = c.certificate;
  }
  return out;
}

const names = (drm) => [...new Set(drm.configs.map((c) => SYSTEMS[c.system]))].join(T(' or ', ' o ')) || drm.unknown;

/**
 * True if the list carries keys in clear (or a server that gives them) for a channel the
 * broadcaster protects **only** with a commercial DRM: the broadcaster did not publish them, so
 * they are not used. Real ClearKey, declared by the manifest, passes.
 */
function keysNotPublished(drm, manifest) {
  if (!drm.configs.length || (!drm.configs.some((c) => Object.keys(c.keys).length) && !drm.configs.every((c) => c.system === CLEARKEY))) return false;
  const m = manifest.toLowerCase(), has = (all) => all.some((x) => m.includes(x));
  return has([
    'edef8ba9-79d6-4ace-a3c8-27dcd51d21ed', // Widevine
    '9a04f079-9840-4286-ab92-e65be0885f95', 'com.microsoft.playready', 'com.widevine',
    'com.apple.streamingkeydelivery', '94ce86fb-07ff-4f43-adb8-93d2fa968ca2', // FairPlay
  ]) && !has(['e2719d58-a985-b3c9-781a-b030af78d30e', '1077efec-c0b2-4d02-ace3-3c1e52e2fb4b', CLEARKEY]);
}

// ------------------------------------------------------------------- licence

const percent = (bytes) => [...bytes].map((b) => (b < 128 && /[\w.~-]/.test(String.fromCharCode(b)) ? String.fromCharCode(b) : '%' + b.toString(16).toUpperCase().padStart(2, '0'))).join('');

/** Fills the placeholders, on the bytes: the request can sit in the body as it is. */
function fill(text, c) {
  const out = [], slot = /\{(CHA|SID|KID|PSSH)-(RAW|B64U|B64|DEC|MD5|UUID|HEX)\}/g;
  let from = 0, m;
  while ((m = slot.exec(text))) {
    const data = m[1] === 'CHA' ? c.bytes : m[1] === 'SID' ? Buffer.from(c.session) : m[1] === 'PSSH' ? c.init : Buffer.from(c.kid, 'hex');
    let value = data;
    if (m[2] === 'B64') value = data.toString('base64');
    else if (m[2] === 'B64U') value = encodeURIComponent(data.toString('base64'));
    else if (m[2] === 'DEC') value = [...data].join(',');
    else if (m[2] === 'MD5') value = crypto.createHash('md5').update(data).digest('hex');
    else if (m[2] === 'HEX') value = data.toString('hex');
    else if (m[2] === 'UUID') value = data.toString('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
    out.push(Buffer.from(text.slice(from, m.index)), Buffer.from(value));
    from = m.index + m[0].length;
  }
  return Buffer.concat(out.concat(Buffer.from(text.slice(from))));
}

/** What to send to the licence server: `{ url, method, headers, body }`. */
function licenseRequest(config, c, embedded, headers) {
  const url = config.url ? fill(config.url, c).toString('utf8') : embedded;
  // A server that wants the request in the address wants it as GET.
  const get = config.get || (!!config.url && config.url.includes('{CHA-') && config.body === undefined);
  let body = config.body === undefined ? c.bytes : fill(config.body, c);
  for (const step of config.wrap) {
    if (step === 'base64') body = Buffer.from(body.toString('base64'));
    else if (step === 'urlenc') body = Buffer.from(percent(body));
  }
  const type = { 'com.microsoft.playready': 'text/xml; charset=utf-8', [CLEARKEY]: 'application/json' }[config.system] || 'application/octet-stream';
  // PlayReady: SOAPAction and the like are written by the DRM module.
  return { url, method: get ? 'GET' : 'POST', headers: mergeHeaders(headers, { 'Content-Type': type }, c.headers, config.headers), body: get ? null : body };
}

const notFound = () => new UserError(T('Licence not found in the answer', 'Licenza non trovata nella risposta'));
const unbase64 = (data) => Buffer.from(data.toString('latin1').replace(/[\s"]/g, ''), 'base64');

function findIn(json, name) {
  if (!json || typeof json !== 'object') return undefined;
  if (!Array.isArray(json) && json[name] !== undefined && json[name] !== null) return json[name];
  for (const k of Object.keys(json)) { const found = findIn(json[k], name); if (found !== undefined) return found; }
  return undefined;
}

/** Path `a/b` from the root; if it is not there, the first field with that name. */
function inJson(text, path) {
  let root, here;
  try { here = root = JSON.parse(text); } catch (e) { throw notFound(); }
  const steps = (path || 'license').split('/').filter(Boolean);
  for (const s of steps) here = here && typeof here === 'object' ? here[s] : undefined;
  if (here === undefined || here === null) here = findIn(root, steps[steps.length - 1]);
  if (Array.isArray(here)) here = here[0];
  if (typeof here !== 'string') throw notFound();
  return here;
}

function inXml(text, path) {
  const name = (path || 'license').split('/').pop().replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const m = new RegExp('<(?:\\w+:)?' + name + '(?:\\s[^>]*)?>([^<]*)</').exec(text);
  if (!m) throw notFound();
  return m[1].trim();
}

/** The licence inside the server's response. */
function licenseFrom(config, response) {
  let out = response;
  for (const step of config.unwrap) {
    if (step === 'base64') out = unbase64(out);
    else if (step === 'json') out = Buffer.from(inJson(out.toString('utf8'), config.path));
    else if (step === 'xml') out = Buffer.from(inXml(out.toString('utf8'), config.path));
    else if (step === 'http') { const i = out.indexOf('\r\n\r\n'); if (i >= 0) out = out.slice(i + 4); } else if (step === 'auto' && /^[\w+/=\s"-]*$/.test(out.toString('latin1'))) out = unbase64(out);
  }
  return out;
}

module.exports = { systemOf, propertiesOf, fromResolver, configFor, impossible, forPage, names, keysNotPublished, licenseRequest, licenseFrom, mergeHeaders, manifestOf };
