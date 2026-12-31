// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'network.dart';

import 'package:storage_core/language.dart';

/// Error of an FTP server, never with the address or the credentials.
final class FtpException implements IOException {
  const FtpException(this.message);
  final String message;

  @override
  String toString() => 'FTP: $message';
}

/// A file taken from an FTP server: `body == null` if it is the same as before.
typedef FtpFile = ({String? tag, Stream<List<int>>? body});

/// True for the addresses [ftpGet] reads.
bool isFtp(Uri url) => url.isScheme('ftp') || url.isScheme('ftps');

/// Downloads [url] (`ftp://`, or `ftps://` = FTP with `AUTH TLS`), a single
/// file, in passive mode.
///
/// - User and password come from a Basic `authorization` HTTP header in
///   [headers], as for http links: this way credentials follow a single road.
///   Without it, the login is `anonymous`.
/// - With [knownTag] equal to the date and size of the file on the server
///   nothing is downloaded.
/// - The body must be read to the very end: only then is it known whether the
///   file is whole. Whoever stops earlier closes the connection.
Future<FtpFile> ftpGet(
  Uri url, {
  Map<String, String> headers = const {},
  String? knownTag,
  Duration timeout = const Duration(seconds: 30),
  SecurityContext? context,
}) async {
  final (user, password) = _login(headers);
  final path = Uri.decodeComponent(url.path).replaceFirst('/', '');
  if (path.isEmpty || path.endsWith('/')) {
    throw FtpException(
      tr('the file name is missing', 'manca il nome del file'),
    );
  }
  for (final s in [user, password, path]) {
    if (s.contains(RegExp(r'[\x00-\x1f]'))) {
      throw FtpException(tr('characters not allowed', 'caratteri non ammessi'));
    }
  }
  final c = _Control(
    await NetworkOptions.connect(
      url.host,
      url.hasPort ? url.port : 21,
      timeout: timeout,
    ),
    url.host,
    timeout,
    context,
  );
  try {
    await c.expect(null, {220});
    if (url.isScheme('ftps')) {
      await c.expect('AUTH TLS', {234});
      await c.secure();
      await c.expect('PBSZ 0', {200});
      await c.expect('PROT P', {200});
    }
    final asked = await c.send('USER $user');
    if (asked.code == 331) {
      final entered = await c.send('PASS $password');
      if (entered.code != 230 && entered.code != 202) {
        throw FtpException(
          tr(
            'user or password not accepted',
            'utente o password non accettati',
          ),
        );
      }
    } else if (asked.code != 230) {
      throw FtpException(tr('user not accepted', 'utente non accettato'));
    }
    await c.expect('TYPE I', {200});
    final date = await c.send('MDTM $path'), size = await c.send('SIZE $path');
    final tag = date.code == 213 && size.code == 213
        ? 'ftp:${date.text.trim()}:${size.text.trim()}'
        : null;
    if (tag != null && tag == knownTag) {
      await c.close();
      return (tag: tag, body: null);
    }
    final data = await c.openData();
    try {
      final started = await c.send('RETR $path');
      if (started.code != 125 && started.code != 150) {
        throw FtpException(
          started.code == 550
              ? tr('file not found', 'file non trovato')
              : tr(
                  'the server refuses the file (${started.code})',
                  'il server rifiuta il file (${started.code})',
                ),
        );
      }
      return (
        tag: tag,
        body: c.body(await c.secureData(data), int.tryParse(size.text.trim())),
      );
    } on Object {
      data.destroy();
      rethrow;
    }
  } on Object {
    c.destroy();
    rethrow;
  }
}

(String, String) _login(Map<String, String> headers) {
  for (final MapEntry(:key, :value) in headers.entries) {
    if (key.toLowerCase() == 'authorization' && value.startsWith('Basic ')) {
      final raw = utf8.decode(base64.decode(value.substring(6)));
      final i = raw.indexOf(':');
      return (raw.substring(0, i), raw.substring(i + 1));
    }
  }
  return ('anonymous', 'anonymous@');
}

typedef _Reply = ({int code, String text});

/// The command connection.
final class _Control {
  _Control(this._socket, this._host, this._timeout, this._context) {
    _listen();
  }

  Socket _socket;
  final String _host;
  final Duration _timeout;
  final SecurityContext? _context;
  bool _secure = false;
  late StreamSubscription<String> _sub;
  final _replies = StreamController<_Reply>();
  late final _next = StreamIterator(_replies.stream);
  String? _multi;

  void _listen() {
    // A write error arrives from the read side anyway.
    _socket.done.ignore();
    _sub = _socket
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _onLine,
          onError: _replies.addError,
          onDone: () {
            if (!_replies.isClosed) unawaited(_replies.close());
          },
        );
  }

  void _onLine(String line) {
    final code = line.length < 3 ? null : int.tryParse(line.substring(0, 3));
    final text = line.length > 4 ? line.substring(4) : '';
    if (_multi case final open?) {
      // Multi-line response: it ends with the same code and a space.
      if (line.startsWith('$open ')) {
        _multi = null;
        _replies.add((code: int.parse(open), text: text));
      }
    } else if (code != null) {
      if (line.length > 3 && line[3] == '-') {
        _multi = line.substring(0, 3);
      } else {
        _replies.add((code: code, text: text));
      }
    }
  }

  Future<_Reply> send(String? command) async {
    if (command != null) _socket.add(utf8.encode('$command\r\n'));
    if (!await _next.moveNext().timeout(_timeout)) {
      throw FtpException(
        tr(
          'the server closed the connection',
          'il server ha chiuso il collegamento',
        ),
      );
    }
    return _next.current;
  }

  Future<_Reply> expect(String? command, Set<int> codes) async {
    final r = await send(command);
    if (codes.contains(r.code)) return r;
    throw FtpException(
      command == 'AUTH TLS'
          ? tr(
              'the server does not offer the encrypted connection',
              'il server non offre il collegamento cifrato',
            )
          : tr(
              'unexpected answer from the server (${r.code})',
              'risposta inattesa del server (${r.code})',
            ),
    );
  }

  Future<void> secure() async {
    _sub.pause();
    _socket = await _wrap(_socket);
    _secure = true;
    _listen();
  }

  Future<Socket> _wrap(Socket s) =>
      SecureSocket.secure(s, host: _host, context: _context).timeout(_timeout);

  /// Passive: `EPSV`, or `PASV` for old servers. The address the server says it
  /// has is ignored: behind a router it is often the internal one.
  Future<Socket> openData() async {
    final extended = await send('EPSV');
    int? port;
    if (extended.code == 229) {
      port = int.tryParse(
        RegExp(r'\|(\d+)\|').firstMatch(extended.text)?[1] ?? '',
      );
    } else {
      final passive = await expect('PASV', {227});
      final m = RegExp(r'\d+,\d+,\d+,\d+,(\d+),(\d+)').firstMatch(passive.text);
      if (m != null) port = int.parse(m[1]!) * 256 + int.parse(m[2]!);
    }
    if (port == null || port < 1 || port > 65535) {
      throw FtpException(
        tr('unexpected answer from the server', 'risposta inattesa del server'),
      );
    }
    // Through the tunnel only the other end knows the real address.
    return NetworkOptions.tunnel?.covers(_host) ?? false
        ? NetworkOptions.connect(_host, port, timeout: _timeout)
        : Socket.connect(_socket.remoteAddress, port, timeout: _timeout);
  }

  Future<Socket> secureData(Socket data) async => _secure ? _wrap(data) : data;

  Stream<List<int>> body(Socket data, int? size) async* {
    try {
      var got = 0;
      await for (final chunk in data) {
        got += chunk.length;
        yield chunk;
      }
      // The server confirms only if it has sent everything.
      final end = await send(null);
      if (end.code != 226 && end.code != 250 || size != null && got < size) {
        throw FtpException(
          tr('file only half received', 'file arrivato a metà'),
        );
      }
      await close();
    } finally {
      data.destroy();
      destroy();
    }
  }

  Future<void> close() async {
    try {
      _socket.add(utf8.encode('QUIT\r\n'));
      await _socket.flush();
    } on IOException {
      // Already closed.
    }
    destroy();
  }

  void destroy() {
    unawaited(_sub.cancel());
    _socket.destroy();
  }
}
