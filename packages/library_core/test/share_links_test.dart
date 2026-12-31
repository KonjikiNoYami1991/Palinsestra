// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

void main() {
  test('Google Drive: file/d e open?id', () {
    expect(
      directDownloadUrl(
        'https://drive.google.com/file/d/1AbC-dEf_9/view?usp=sharing',
      ),
      'https://drive.google.com/uc?export=download&id=1AbC-dEf_9',
    );
    expect(
      directDownloadUrl('https://drive.google.com/open?id=XYZ'),
      'https://drive.google.com/uc?export=download&id=XYZ',
    );
    // Folders and strange links: unchanged.
    const folder = 'https://drive.google.com/drive/folders/abc';
    expect(directDownloadUrl(folder), folder);
  });

  test('Nextcloud e WebDAV', () {
    const share = 'https://nuvola.example/index.php/s/AbCdEf123456789';
    expect(directDownloadUrl(share), '$share/download');
    expect(directDownloadUrl('$share/'), '$share/download');
    expect(directDownloadUrl('$share/download'), '$share/download');
    // Any other short link is not touched.
    expect(directDownloadUrl('https://x.example/s/abc'), endsWith('/s/abc'));
    expect(
      directDownloadUrl('webdavs://a:b@nas.example/dav/tv.m3u'),
      'https://a:b@nas.example/dav/tv.m3u',
    );
  });

  test('Dropbox: dl=1, vecchi e nuovi link', () {
    expect(
      directDownloadUrl('https://www.dropbox.com/s/abc123/lista.m3u?dl=0'),
      'https://www.dropbox.com/s/abc123/lista.m3u?dl=1',
    );
    expect(
      directDownloadUrl(
        'https://www.dropbox.com/scl/fi/xyz/tv.m3u8?rlkey=k1&dl=0',
      ),
      'https://www.dropbox.com/scl/fi/xyz/tv.m3u8?rlkey=k1&dl=1',
    );
  });

  test('OneDrive: API di condivisione in base64url senza "="', () {
    final out = directDownloadUrl('https://1drv.ms/u/s!AbCdEf');
    expect(
      out,
      'https://api.onedrive.com/v1.0/shares/'
      'u!aHR0cHM6Ly8xZHJ2Lm1zL3UvcyFBYkNkRWY/root/content',
    );
    expect(out, isNot(contains('=')));
  });

  test('altri indirizzi e file locali invariati', () {
    for (final u in [
      'http://example.com/lista.m3u',
      '/home/utente/lista.m3u',
      r'C:\liste\tv.m3u',
      'non è un link',
    ]) {
      expect(directDownloadUrl(u), u);
    }
  });
}
