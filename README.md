<p align="center">
  <img src="img/logo.svg" alt="meinEinkauf" width="420">
</p>

<p align="center">
  <b>The shopping list for your household – private, end-to-end encrypted and self-hosted.</b><br>
  Android · Browser · your own server
</p>

<p align="center">
  <a href="README.de.md">🇩🇪 Deutsch</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases">Download</a> ·
  <a href="server/README.md">Run a server</a> ·
  <a href="LICENSE">MIT License</a>
</p>

<p align="center">
  <a href="https://github.com/robatsh/meinEinkauf/actions/workflows/tests.yml"><img src="https://github.com/robatsh/meinEinkauf/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest"><img src="https://img.shields.io/github/v/release/robatsh/meinEinkauf" alt="Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
</p>

---

> **Note:** The app and its documentation are currently available in **German only**.

## Why meinEinkauf?

Most shopping list apps want an account with someone else's cloud, show ads or
collect data. meinEinkauf works the other way round:

- **Works without an account.** Local lists live on your phone or in your
  browser – offline, no sign-up.
- **Share with your household on your own server.** One small Docker container,
  SQLite, nothing else.
- **The server can't read your lists.** Lists and items are encrypted on the
  device (AES-256-GCM). The server only stores ciphertext.
- **Log in and everything is there.** Like a password manager: sign in on a new
  phone or in the browser and all your households appear. The app sends a
  derived proof. Only when migrating a legacy account does it ask for permission
  to send your password over HTTPS.
- **No Google, no tracking, no ads.** No Play Services, no push services, no
  analytics. The QR scanner is built on zxing-cpp.

## Features

- 📝 Multiple lists, items with quantity and unit – type “2 kg flour” and it is split for you
- 🛒 Shopping mode with big touch targets; the screen stays on
- 👨‍👩‍👧 Households with members, roles and invitations by link or QR code
- 🔄 Near real-time sync, offline editing, conflict-free merging per field
- 🔐 End-to-end encryption, optional two-factor login (authenticator app or email), recovery key
- 🔗 API keys let other apps (e.g. a recipe app) add items to a list – still end-to-end encrypted
- 📊 Monthly review: what you bought most, what you bought twice
- 🎨 Material You, follows your system's light/dark mode and colours
- 🛠️ Admin area for operators: registration modes, SMTP, account cleanup, brute-force protection, backups, legal pages

## Get started

**Just the app:** download the APK from [Releases](https://github.com/robatsh/meinEinkauf/releases) and start
with local lists. No server needed.

**Shared lists:** run your own server with Docker Compose. A ready-made image
is published as `ghcr.io/robatsh/meineinkauf` – see the
[quick start](server/README.md#schnellstart-mit-fertigem-image) or the
[step-by-step guide](server/README.md#server-einrichten-schritt-für-schritt).
The server also serves the web version at `/app/`.

## Documentation

| | |
| --- | --- |
| [Features](docs/funktionsuebersicht.md) | Everything the app and server can do |
| [Architecture & security](docs/architektur.md) | Encryption, login, sync protocol, API keys |
| [Server](server/README.md) | Setup, administration, REST API, updates and backups |
| [Tips & tricks](docs/tipps-und-tricks.md) | Quick input, units, review rules, developer options, pitfalls (German) |
| [App](app/README.md) | Structure, building for Android and web |
| [API for other apps](docs/api-fuer-apps.md) | Add items to a list from your own app (curl, Kotlin, JavaScript) |
| [Shared package](shared/README.md) | Data model, sync protocol and crypto used by app and server |
| [Contributing](CONTRIBUTING.md) | Rules, versioning scheme and release process (German) |

## Get involved

We'd love to hear from you: bugs, things that don't work well, wishes and
ideas – no coding needed. [Report a bug](https://github.com/robatsh/meinEinkauf/issues/new?template=fehler.yml)
or [share an idea](https://github.com/robatsh/meinEinkauf/issues/new?template=wunsch.yml)
(English is fine). Pull requests are welcome too, see
[Contributing](CONTRIBUTING.md). Security issues: please report privately,
see [SECURITY.md](SECURITY.md).

## License

meinEinkauf is released under the [MIT License](LICENSE). Third-party notices
are listed in [NOTICE](NOTICE).
