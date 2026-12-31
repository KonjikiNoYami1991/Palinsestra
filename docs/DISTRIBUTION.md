<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Distribution: stores and public download

Analysis of 28/12/2026. **Registrations, payments and submissions are decided by the user.** Today it is installed from the home network
([guide](guide/installare-su-tv.md)).

## Stores

| | Google Play | Amazon Appstore | LG Apps |
|---|---|---|---|
| Covers | phones, Android TV, Google TV | Fire TV with Fire OS | LG TVs: the only stable way |
| Cost | $25 | not stated in the pages read | [not stated by LG](https://www.ottengine.com/blog/lg-seller-lounge-explained) |
| Time | first [12 people testing for 14 days](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en) (personal accounts) | not declared | not declared; some suggest counting on three weeks |
| Who registers | person or company, with verified identity | Amazon developer account | [person or company](https://www.ottengine.com/blog/lg-seller-lounge-explained) |
| What it wants | tests, listing, data declarations | [third-party licence documents](https://developer.amazon.com/docs/app-submission/understanding-submission.html), 64-bit build | [ipk, images, usage walkthrough, self-check list](https://webostv.developer.lge.com/distribute/app-approval-process); then tests and content review |

**Obstacles for Palinsestra**
- **IPTV player.** None of the pages read forbids a player without channels, but all of them leave the last word on content
  to the store. Listing and screenshots only with own or free channels, no lists included, a legal test list for the reviewer.
- **GPL.** With Google Play and Amazon there is a strong precedent: VLC, which is GPL, is on the
  [Amazon Appstore, for Vega OS too](https://jbkempf.com/blog/2026/vlc-vegaos/). The source must be made available to whoever receives the app,
  and the repository has been public since 29/12/2026: this requirement is already met. For LG no precedents were found: the terms of the contract must be read, and they are
  shown after registration. This is not legal advice.
- **Installer.** Google Play [does not allow](https://support.google.com/googleplay/android-developer/answer/12085295?hl=en)
  self-updating outside the store, nor the permission to install packages if that is not the purpose of the app. "Install on a TV"
  does not use that permission, but in the version for Play it is better to remove it.
- **Name.** The stores may show the name of the publisher: to be checked before registering, since the real one must not
  appear.

**Advice:** first the tests on real devices, then LG (it is where it is needed most), Amazon and Google last.

## Android developer verification
Since September 2026 Google requires apps to be registered by a verified developer. It applies in Brazil, Indonesia, Singapore
and Thailand, [in the rest of the world from 2027](https://developer.android.com/developer-verification/guides); for Italy there is
no date. [Whoever installs through debugging is exempt](https://developer.android.com/developer-verification/guides/faq), so "Install
on a TV" will keep working. The download with a QR code may instead require the procedure for expert users, with a day's
wait. Remedies: full account ($25) or limited distribution (free, 50 devices at most according to the FAQ).

## Now that the repository is public
1. Publish APK and ipk at a fixed address, with sha256 fingerprint and version number in a separate file.
2. `TvInstaller` downloads them by itself into `installers/`, in place of **Choose the file…**; the `/installa` page stays the same.
3. The Android app can announce a new version and open its download: it is installed by hand only once.
4. A short address (or a Downloader code) leading to the page, for those who do not yet have Palinsestra anywhere.
