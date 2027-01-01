// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Service inside the webOS app. A page on the TV can neither read lists and guides from other sites
// nor choose the headers: a service can. It lives only as long as the app keeps the `start` request
// open: webOS closes it by itself a few seconds later.
//
// Here and in the other files no syntax newer than Node 12 (webOS 22).
'use strict';
const { T } = require('./lang');
const Service = require('webos-service');
const { LocalServer } = require('./server');
const { Tunnel } = require('./tunnel');

const service = new Service('org.palinsestra.tv.service');
const clients = new Set();
let server = null;

service.register('start', (message) => {
  if (message.isSubscription) clients.add(message.uniqueToken);
  if (!server) server = new LocalServer();
  server.listen().then(
    ({ port, logos, token }) => message.respond({ returnValue: true, subscribed: !!message.isSubscription, port, logos, token }),
    () => message.respond({ returnValue: false, errorText: T('The internal service does not start', 'Il servizio interno non parte') }),
  );
}, (message) => {
  clients.delete(message.uniqueToken);
  if (clients.size === 0) rest();
});

/**
 * Nobody is asking any more: it closes. Not while the page with Twitch's player is in the app's place:
 * coming back, the lists would have to be read all over again.
 */
let resting = null;
function rest() {
  if (!server || resting) return;
  if (!server.awaited) { server.close(); server = null; return; }
  let held = null, over = false;
  const finish = () => { if (held) service.activityManager.complete(held, {}, () => {}); held = null; };
  service.activityManager.create('twitch', (a) => { held = a; if (over) finish(); });
  resting = setInterval(() => {
    if (clients.size === 0 && server.awaited) return;
    clearInterval(resting);
    resting = null;
    over = true;
    finish();
    if (clients.size === 0) rest();
  }, 10000);
}

// `{ server }`: the page of a Palinsestra server from this TV's own address (tunnel.js). Whoever asks
// goes away at once, towards that page: an activity of its own keeps the service open.
let tunnel = null, activity = null;
service.register('tunnel', (message) => {
  if (!tunnel) {
    service.activityManager.create('tunnel', (a) => { activity = a; });
    tunnel = new Tunnel(() => {
      tunnel = null;
      if (activity) service.activityManager.complete(activity, {}, () => {});
      activity = null;
    });
  }
  tunnel.lead(String(message.payload.server || '')).then(
    (address) => message.respond({ returnValue: true, address }),
    () => message.respond({ returnValue: false, errorText: T('The internal service does not start', 'Il servizio interno non parte') }),
  );
});
