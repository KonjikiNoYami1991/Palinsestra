// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// From a name in a YouTube link to the channel's identifier, the only one the official player
// accepts, through the feed YouTube publishes for news readers. Same rules as
// server/lib/src/youtube.dart.
'use strict';
const { open, readAll, UserError } = require('./http');
const { M3uReader } = require('./m3u');
const { officialOf } = require('./official');
const { T } = require('./lang');

const NAME = /^[\w.-]{1,60}$/, FEED = 'https://www.youtube.com/feeds/videos.xml';
const plain = (text) => text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
const entities = (text) => text.replace(/&(amp|lt|gt|quot|#39|apos);/g, (all, e) => ({ amp: '&', lt: '<', gt: '>', quot: '"' }[e] || '\''));

/**
 * The feed knows only the old user names. In `/user/<name>` that is what the link says; `@name` and
 * `/c/<name>` may belong to somebody else, so the channel found must also be called like the link
 * or like the entry of the list: otherwise another channel could open.
 */
const sameChannel = (title, names) => {
  const wanted = names.map(plain).filter(Boolean);
  return [title].concat(title.split(/[/|]|\s[-–]\s/)).some((t) => wanted.includes(plain(t)));
};

/** An address of YouTube is never a file to download: it is a channel (see `load`). */
function isLink(link) {
  try { return /^(youtu\.be|((www|m)\.)?youtube\.com)$/.test(new URL(link.trim()).hostname); } catch (e) { return false; }
}

const wanted = () => new UserError(T('The link with the channel\'s code is needed: youtube.com/channel/UC…. On the channel\'s page open its description, then “Share channel” and “Copy channel ID”',
  'Serve il link col codice del canale: youtube.com/channel/UC…. Nella pagina del canale apri la descrizione, poi «Condividi canale» e «Copia ID canale»'));
const line = (text) => entities(text).replace(/[\x00-\x1f\x7f]+/g, ' ').trim();
const inside = (re, text) => (re.exec(text) || [])[1];

/** The feed of a channel as a playlist: `{ id, title, text }`, or `null`. */
function playlist(xml) {
  const parts = xml.split('<entry>'), head = parts.shift();
  const code = inside(/<yt:channelId>(?:UC)?([\w-]{22})<\/yt:channelId>/, head), title = inside(/<title>([^<]*)<\/title>/, head);
  if (!code || title === undefined) return null;
  const id = 'UC' + code, name = line(title), group = ' group-title="' + name.replace(/"/g, '\'') + '",';
  let text = '#EXTM3U\n#EXTINF:-1' + group + name + ' · LIVE\nhttps://www.youtube.com/channel/' + id + '/live\n';
  for (const e of parts) {
    const video = inside(/<yt:videoId>([\w-]{6,20})<\/yt:videoId>/, e), picture = inside(/<media:thumbnail [^>]*?url="(https:\/\/[^"]+)"/, e);
    if (video) text += '#EXTINF:-1' + (picture ? ' tvg-logo="' + line(picture) + '"' : '') + group + (line(inside(/<title>([^<]*)<\/title>/, e) || '') || video) + '\nhttps://www.youtube.com/watch?v=' + video + '\n';
  }
  return { id, title: name, text };
}

/**
 * A YouTube channel as a list: its live stream and its latest videos, from the feed YouTube publishes
 * for every channel (developers.google.com/youtube/v3/guides/push_notifications). No account, no key,
 * no page read. Same rules as packages/library_core/lib/src/youtube_feed.dart.
 */
async function load(link, name, way, feed) {
  const o = officialOf(link) || {}, user = o.user || o.name;
  let id = new URL(link).searchParams.get('channel_id') || (o.embed && o.embed.kind === 'live' ? o.embed.id : '');
  if (!/^UC[\w-]{22}$/.test(id)) id = null;
  if (!id && !(user && NAME.test(user))) throw wanted();
  let xml;
  try { xml = await readAll((feed || FEED) + (id ? '?channel_id=' + id : '?user=' + encodeURIComponent(user)), Object.assign({ max: 4 * 1024 * 1024 }, way)); } catch (e) {
    if (e.status === 404) throw id ? new UserError(T('YouTube does not know this channel', 'YouTube non conosce questo canale')) : wanted();
    throw e;
  }
  const found = playlist(xml.toString('utf8'));
  if (!found) throw new UserError(T('YouTube does not say what is on this channel', 'YouTube non dice che cosa c\'è su questo canale'));
  if (!id && o.name && !sameChannel(found.title, [o.name, name || ''])) throw wanted();
  const reader = new M3uReader();
  reader.write(Buffer.from(found.text));
  return Object.assign(reader.end(), { title: found.title, url: 'https://www.youtube.com/channel/' + found.id });
}

class Youtube {
  constructor(feed) {
    this.feed = feed || FEED;
    this.known = new Map();
  }

  /** `{ id, title }` of the old user name `name`; `null` if YouTube does not know it or does not answer. */
  async look(name) {
    const key = name.toLowerCase();
    if (!NAME.test(name)) return null;
    if (this.known.has(key)) return this.known.get(key);
    let found = null;
    try {
      const res = await open(this.feed + '?user=' + encodeURIComponent(name), { timeout: 10000 });
      found = await new Promise((done) => {
        let text = '';
        const end = (value) => { clearTimeout(timer); res.destroy(); done(value); };
        const timer = setTimeout(() => end(null), 10000);
        res.setEncoding('utf8');
        // The first lines are enough: the videos are not needed.
        res.on('data', (part) => {
          text += part;
          const id = /<yt:channelId>(?:UC)?([\w-]{22})</.exec(text), title = /<title>([^<]*)</.exec(text);
          if (id && title) end({ id: 'UC' + id[1], title: entities(title[1]) });
          else if (text.length > 100000) end(null);
        });
        res.on('end', () => end(null));
        res.on('error', () => end(null));
      });
    } catch (e) { /* no network, or nobody has that name: the page offers to open YouTube */ }
    if (found) this.known.set(key, found);
    return found;
  }

  /** Identifier for the official player; `null` if it is not certain. `title`: the entry of the list. */
  async channelOf(official, title) {
    const found = await this.look(official.user || official.name || '');
    return found && (official.user || sameChannel(found.title, [official.name, title])) ? found.id : null;
  }
}

/**
 * The page with YouTube's player inside. The app's pages are files, and YouTube wants to know who
 * hosts its player (`Referer`): this one has an address. It only passes on the messages between the
 * player and the app's page, which controls it with YouTube's public API. Every TV has the same
 * address here, so `widget_referrer` adds which app it is, in the form YouTube asks for.
 */
const APP = 'https://org.palinsestra.tv';
function playerPage(kind, id, nonce) {
  const q = new URLSearchParams({ autoplay: '1', playsinline: '1', enablejsapi: '1', widget_referrer: APP });
  if (kind === 'live') q.set('channel', id);
  const url = 'https://www.youtube.com/embed/' + (kind === 'live' ? 'live_stream' : id) + '?' + q;
  return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>YouTube</title>'
    + '<style nonce="' + nonce + '">html,body,iframe{margin:0;border:0;width:100%;height:100%;display:block;background:#000;overflow:hidden}</style></head><body>'
    + '<iframe title="YouTube" tabindex="-1" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin"></iframe>'
    + '<script nonce="' + nonce + '">(function () {'
    + 'var site = "https://www.youtube.com", frame = document.querySelector("iframe");'
    + 'addEventListener("message", function (e) {'
    + 'if (e.source === frame.contentWindow && e.origin === site) parent.postMessage(e.data, "*");'
    + 'else if (e.source === parent) frame.contentWindow.postMessage(e.data, site); });'
    // The keys must stay with the app.
    + 'setInterval(function () { if (document.activeElement === frame) frame.blur(); }, 500);'
    + 'frame.onload = function () { parent.postMessage("loaded", "*"); };'
    + 'frame.src = ' + JSON.stringify(url).replace(/</g, '\\u003c') + ' + "&origin=" + encodeURIComponent(location.origin); })();</script></body></html>';
}

const playable = (kind, id) => (kind === 'video' && /^[\w-]{6,20}$/.test(id || '')) || (kind === 'live' && /^UC[\w-]{10,30}$/.test(id || ''));

module.exports = { isLink, load, Youtube, sameChannel, playerPage, playable };
