<p align="center">
  <img src="img/logo.svg" alt="meinEinkauf" width="420">
</p>

<p align="center">
  <b>The shopping list for your household – private, end-to-end encrypted and self-hosted.</b><br>
  Android · Browser · your own server
</p>

<p align="center">
  <a href="README.de.md">🇩🇪 Deutsch</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest/download/meinEinkauf.apk"><b>Download Android APK</b></a> ·
  <a href="https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml">Docker Compose</a> ·
  <a href="https://github.com/robatsh/meinEinkauf/releases/latest">Release</a> ·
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

My son wanted to add something to our shopping list from home while I was
already at the store. Today our list lives on our own server. I can check
things off even when there’s no signal between the shelves. Once I’m back
online, I see what the family added while I was away.

**One Docker container can serve many families.** Friends and neighbours can create their own households on your server. Each household has separate members, lists and encryption keys. The operator handles updates and backups for everyone.

## Features

| What you want to do | How it works |
| --- | --- |
| Shop on your own | Local lists stay on your Android device or in that browser. No account required. |
| Plan on a computer | Open `/app/` on your server from Windows, macOS or Linux. Sign in to the same server on your phone and use a household list to sync across devices. |
| Invite someone | Any household member can send a private link or show a QR code for the Android app to scan. Each invitation works once, expires after seven days and grants access to all lists in that household. |
| Shop for several households | Keep your flatmates on your server and your family on theirs in one app. Each household has its own key and syncs independently. Move lists between households or back to local storage. |
| Shop in the store | Type “2 kg flour”, combine matching items and see who added or checked off each one. Every item shows how much to buy right under its name (“1 kg”, “3 Stk” or “keine Menge”). Shopping mode offers large controls and keeps the Android screen awake. |
| Lose reception | Keep editing lists already on your device. When you reconnect, check marks and content changes merge separately. |
| Look back | Monthly reviews show frequent purchases, duplicates and items left on the list for weeks. Calculations run locally without tracking individuals. |

### Small details that help in the store

- Enter “milk 2x”, “1,5 l milk” or “500g flour” and press Enter to move straight to the next item.
- Matching requests share a row. Use the pencil to edit just one request. You can hide contributor names on each device.
- Clearing checked items keeps your monthly history. Unchecking a purchase within 24 hours also corrects the review.

[Practical examples, limitations and related tests (German)](docs/funktionsuebersicht.md#praxisfragen)

## Get started

Pull the latest image, then use the [Compose file](https://raw.githubusercontent.com/robatsh/meinEinkauf/main/server/compose.image.yaml) for setup.

```sh
docker pull ghcr.io/robatsh/meineinkauf:latest
```

1. **Start the server.** The [Docker Compose quick start](server/README.md#schnellstart-mit-fertigem-image)
   bundles the server, SQLite and web app for x86-64 Linux. On the same
   computer, open `http://127.0.0.1:18080/app/`.
2. **Set up access.** [Create your account and configure administration](server/README.md#server-einrichten-schritt-für-schritt),
   restrict registration and [set up HTTPS for other devices](server/zugang.md).
   Use `/admin` to manage SMTP, login restrictions, backups and legal pages.
3. **Try sharing.** [Download the Android APK](https://github.com/robatsh/meinEinkauf/releases/latest/download/meinEinkauf.apk)
   or open the web app. Create a household, invite someone, add an item on
   your computer and check it off on your phone to verify sync.

**What happens to my existing lists?** If no household is connected and
you create one, it takes in all local lists on that device. Review them
before inviting anyone. Joining by invitation keeps existing lists local.
Use “Verschieben …” to share individual lists.

## Connect other apps

Household managers can create a key under **Haushalt → Verbundene Apps →
API-Key erstellen**. Each key targets exactly one household list. A recipe
app can add ingredients without reading any list. Detailed feedback on its
own items is off by default. Set a daily limit or expiry date, pause access
or delete individual keys. Each key has a 90-day summary of items added,
purchased and deleted. [API examples and status queries](docs/api-fuer-apps.md)

## Security and recovery

- Regular sync uses end-to-end encryption for lists and items. The server
  processes account information, household names, memberships and technical
  metadata. Server administrators do not automatically join households.
- **API submissions** briefly reach the server as plaintext in memory.
  It encrypts them for household devices before storage. A device imports
  them on its next sync.
- Optional two-factor authentication supports an authenticator app or email.
  Ten single-use codes can replace the second factor. Save the separate
  **recovery key** from your profile in case you reset your password with
  no device still signed in. Database backups alone cannot decrypt lists.
- Revoke a lost device under “Meine Geräte”. Key rotation during sync protects
  future changes. Previously received data may remain on the old device.

No ads, tracking or Google Play Services. The QR scanner uses zxing-cpp.

## Looking ahead

Two public proposals are open for discussion, [MCP integration](https://github.com/robatsh/meinEinkauf/issues/1)
and [an Alexa skill](https://github.com/robatsh/meinEinkauf/issues/2).
Neither is implemented or scheduled. The list API is available today.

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
