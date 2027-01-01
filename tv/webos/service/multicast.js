// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Channels broadcast on the home network (`udp://@239.0.0.1:1234`, `rtp://…`): a web page cannot
// receive them, a service can. They come out as a continuous MPEG-TS stream.
'use strict';
const { T } = require('./lang');
const dgram = require('dgram');
const os = require('os');
const { UserError } = require('./http');

const SILENCE = 10000;

/** `{ host, port, rtp }` from `udp://[source@]239.0.0.1:1234`, or `null`. */
function addressOf(url) {
  const m = /^(udp|rtp):\/\/(?:[^@/]*@)?(\d+\.\d+\.\d+\.\d+)?:(\d+)/i.exec(url);
  if (!m || Number(m[3]) < 1 || Number(m[3]) > 65535) return null;
  return { host: m[2] || '', port: Number(m[3]), rtp: m[1].toLowerCase() === 'rtp' };
}
const isMulticast = (url) => addressOf(url) !== null;

/** The MPEG-TS inside an RTP packet; some send it in `udp://` links too. */
function payload(packet) {
  if (packet[0] === 0x47 || packet.length < 12 || packet[0] >> 6 !== 2) return packet;
  let at = 12 + (packet[0] & 15) * 4;
  if (packet[0] & 16) at += 4 + (packet.length >= at + 4 ? packet.readUInt16BE(at + 2) * 4 : 0);
  const end = packet.length - (packet[0] & 32 ? packet[packet.length - 1] : 0);
  return at < end ? packet.slice(at, end) : packet.slice(0, 0);
}

/** Sends to `res` what arrives from `url`, until whoever watches closes. */
function relay(url, res) {
  const from = addressOf(url), socket = dgram.createSocket({ type: 'udp4', reuseAddr: true });
  return new Promise((done, failed) => {
    let started = false, timer;
    const end = (error) => {
      clearTimeout(timer);
      try { socket.close(); } catch (e) { /* already closed */ }
      if (!started && error) failed(error); else { if (error) res.destroy(); done(); }
    };
    const wait = () => { clearTimeout(timer); timer = setTimeout(() => end(new UserError(T('Nothing arrives from this channel: it is broadcast on the local network, so the TV must be on the same one (often only by cable)', 'Da questo canale non arriva niente: è trasmesso sulla rete di casa, e la TV deve stare nella stessa (spesso solo col cavo)'))), SILENCE); };
    socket.on('error', () => end(new UserError(T('The TV cannot receive this channel from the local network', 'La TV non riesce a ricevere questo canale dalla rete di casa'))));
    socket.on('message', (packet) => {
      const data = payload(packet);
      if (!data.length) return;
      wait();
      if (!started) { started = true; res.setHeader('Content-Type', 'video/mp2t'); res.setHeader('Cache-Control', 'no-store'); }
      // If whoever watches is slow, better to lose a piece than to fill the memory.
      if (res.writableLength < 8 * 1024 * 1024) res.write(data);
    });
    res.on('close', () => end());
    wait();
    socket.bind(from.port, () => {
      if (!/^2(2[4-9]|3\d)\./.test(from.host)) return;
      const all = Object.values(os.networkInterfaces()).reduce((a, b) => a.concat(b), []).filter((i) => (i.family === 'IPv4' || i.family === 4) && !i.internal);
      // Cable and Wi-Fi: it is asked on both, it is not known which one it arrives from.
      let joined = false;
      for (const i of all) try { socket.addMembership(from.host, i.address); joined = true; } catch (e) { /* not from this one */ }
      if (!joined) try { socket.addMembership(from.host); } catch (e) { end(new UserError(T('The TV cannot receive this channel from the local network', 'La TV non riesce a ricevere questo canale dalla rete di casa'))); return; }
      try { socket.setRecvBufferSize(2 * 1024 * 1024); } catch (e) { /* the system's stays */ }
    });
  });
}

module.exports = { isMulticast, relay, payload, addressOf };
