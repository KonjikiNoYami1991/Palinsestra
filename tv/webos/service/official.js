// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// YouTube and Twitch channels: the link is recognised and the official app or page is opened, never
// the stream. Same rules as packages/library_core/lib/src/official.dart.
'use strict';

const YOUTUBE = /^(youtube\.com|(www|m)\.youtube\.com|(www\.)?youtube-nocookie\.com)$/;
const TWITCH = /^((www|m|go)\.)?twitch\.tv$/;
const PAGES = ['directory', 'downloads', 'jobs', 'login', 'p', 'search', 'settings', 'signup', 'store', 'subscriptions', 'turbo', 'videos', 'wallet'];

const youtube = (id) => (/^[\w-]{6,20}$/.test(id || '') ? { service: 'YouTube', url: 'https://www.youtube.com/watch?v=' + id, video: id } : null);
const youtubeLive = (id) => (/^UC[\w-]{10,30}$/.test(id || '') ? { service: 'YouTube', url: 'https://www.youtube.com/channel/' + id + '/live' } : null);
const youtubePage = (path) => ({ service: 'YouTube', url: 'https://www.youtube.com' + path });
const twitch = (path) => ({ service: 'Twitch', url: 'https://www.twitch.tv/' + path });
const live = (name) => { const n = (name || '').toLowerCase(); return /^\w{2,25}$/.test(n) && !PAGES.includes(n) ? twitch(n) : null; };
const recorded = (id) => (/^v?\d+$/.test(id || '') ? twitch('videos/' + id.replace('v', '')) : null);
const clip = (slug) => (/^[\w-]{3,120}$/.test(slug || '') ? { service: 'Twitch', url: 'https://clips.twitch.tv/' + slug } : null);

/** `{ service, url, video? }`, or `null` if [link] is neither YouTube nor Twitch. */
function officialOf(link) {
  if (!/^(https?|plugin):\/\//i.test(link)) return null;
  let u;
  // `plugin:` is not among the schemes URL splits into host and path.
  const kodi = /^plugin:/i.test(link);
  try { u = new URL(kodi ? link.replace(/^plugin:/i, 'http:') : link); } catch (e) { return null; }
  const q = u.searchParams, path = u.pathname.split('/').filter(Boolean), [a, b] = path;
  if (kodi) {
    if (u.hostname === 'plugin.video.youtube') return youtube(q.get('video_id') || q.get('videoid')) || youtubeLive(q.get('channel_id') || (a === 'channel' ? b : ''));
    if (u.hostname === 'plugin.video.twitch') return live(q.get('channel_name') || (a === 'playLive' ? b : '')) || recorded(q.get('video_id'));
    return null;
  }
  if (u.hostname === 'youtu.be') return youtube(a);
  if (YOUTUBE.test(u.hostname)) {
    if (a === 'watch') return youtube(q.get('v'));
    if (a === 'embed' && b === 'live_stream') return youtubeLive(q.get('channel'));
    if (['embed', 'live', 'shorts', 'v'].includes(a)) return youtube(b);
    if (a === 'channel') return youtubeLive(b);
    if ((a === 'c' || a === 'user') && b) return youtubePage('/' + a + '/' + b + '/live');
    if (a && a.length > 1 && /^(@|%40)/.test(a)) return youtubePage('/' + a + '/live');
    return null;
  }
  if (TWITCH.test(u.hostname)) return a === 'videos' ? recorded(b) : b === 'clip' ? clip(path[2]) : live(a);
  if (u.hostname === 'player.twitch.tv') return live(q.get('channel')) || recorded(q.get('video'));
  if (u.hostname === 'clips.twitch.tv') return clip(a === 'embed' ? q.get('clip') : a);
  return null;
}

module.exports = { officialOf };
