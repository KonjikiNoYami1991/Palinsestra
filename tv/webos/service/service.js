// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Servizio dentro l'app per webOS. Una pagina della TV non può leggere liste e
// guide da altri siti né scegliere le intestazioni: un servizio sì. Vive solo
// mentre l'app tiene aperta la richiesta `start`: webOS lo chiude da sé pochi
// secondi dopo.
//
// Qui e negli altri file niente sintassi più nuova di Node 12 (webOS 22).
'use strict';
const Service = require('webos-service');
const { LocalServer } = require('./server');

const service = new Service('org.palinsestra.tv.service');
const clients = new Set();
let server = null;

service.register('start', (message) => {
  if (message.isSubscription) clients.add(message.uniqueToken);
  if (!server) server = new LocalServer();
  server.listen().then(
    ({ port, logos, token }) => message.respond({ returnValue: true, subscribed: !!message.isSubscription, port, logos, token }),
    () => message.respond({ returnValue: false, errorText: 'Il servizio interno non parte' }),
  );
}, (message) => {
  clients.delete(message.uniqueToken);
  if (clients.size === 0 && server) { server.close(); server = null; }
});
