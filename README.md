# NEXUS — Personal Knowledge Intelligence for iPhone

NEXUS turns your own data (Instagram, Facebook, Messenger, WhatsApp, Google, Spotify, ChatGPT and
more exports, plus on-device sources) into a private, on-device model of you: knowledge graph,
timeline, personality, life analysis, holistic synthesis, a conversation twin, an animated
storybook and a ChatGPT-style assistant — all running locally with no API keys.

* `NexusKit/` — platform-independent core (storage, importers, analysis, prompt formats). `swift test` runs on macOS and Linux.
* `App/` — SwiftUI iOS app, local AI runtime (llama.cpp + Apple Foundation Models + Vision/NaturalLanguage/Speech).
* `scripts/build-llama.sh` — builds the pinned llama.cpp (with Metal + mtmd multimodal) as `Vendor/llama.xcframework`.
* `.github/workflows/ios.yml` — CI: core tests, unsigned IPA, ad-hoc IPA with entitlements, simulator tests, downloadable pre-release.

## Build locally (macOS + Xcode 26 or newer)

```bash
scripts/build-llama.sh            # once; produces Vendor/llama.xcframework
brew install xcodegen
xcodegen generate
open NEXUS.xcodeproj
```

## Features

* **Home** — greeting, archetype, stats, Discover cards, Memory Lane (a random moment you wrote), Reconnect (people you've drifted from).
* **Explore** — interactive Knowledge Graph, Timeline with "On this day", People & relationships, Interests (rising/fading), Rhythms & habits,
  Music/video/media taste, Words & language with Word Trends, Year in Review slides, Discover (shareable images), self-knowledge Quiz, Files.
* **You** — Badges, Personality (Big Five with confidence ranges, type, values, RIASEC, communication/thinking style), Life Analysis
  (life wheel, chapters, strengths, growth areas, goals, directions), Whole-Person Synthesis + PDF Life Report, Conversation Twins (text and voice),
  animated Storybook with narration and music, Journal with AI reflections, Goals, Mini-IPIP self-report.
* **Chat** — ChatGPT-style assistant over your data with files, photos and videos; Fast mode or Deep mode (AI Council).
* **Connect** — imports (always via a local copy), export guides, on-device sources, account connectors, import history.
* **Extras** — sample life for exploring before importing, daily insight notifications, Siri shortcuts, Face ID lock, backup.

## Install on iPhone

Every push builds two IPAs and attaches them to a GitHub pre-release (`nexus-<branch>`, or `nexus-latest` on `main`):

| File | Use with | Notes |
| --- | --- | --- |
| `NEXUS-unsigned.ipa` | Sideloadly, AltStore, SideStore, Xcode | The tool signs it with your Apple ID. |
| `NEXUS-adhoc-entitlements.ipa` | TrollStore | Keeps `increased-memory-limit` + `extended-virtual-addressing`, so larger models fit in RAM. |

The app targets iOS 18+ and is built with the newest Xcode available on GitHub runners; it runs on iOS 26/27 and
uses Apple Intelligence (Foundation Models) automatically where the device supports it.

## Bring your data

* **Connect › Choose files / Folder** — Instagram and Facebook/Messenger exports (ZIP or JSON, split archives OK), WhatsApp
  chats, Telegram, X/Twitter, Discord, Snapchat, TikTok, Google Takeout (My Activity, Maps, Chrome, Keep, YouTube),
  Spotify, ChatGPT/Claude, Netflix, Goodreads, Letterboxd, Amazon, Strava, LinkedIn, Reddit, Apple Health, mail (MBOX/EML),
  contacts (VCF), calendars (ICS) and any CSV/JSON/TXT. Each service has an in-app export guide.
* **Files app** — drop exports into *On My iPhone › NEXUS › Import*; they are imported on next launch.
* **Re-importing** — a file already imported is detected by fingerprint. *Rescan for updates* merges only new and changed
  records; nothing is duplicated.
* **On this iPhone** — Contacts, Calendar, Reminders, Photos (on-device Vision labels), Health, Music, Motion, Location.
* **Accounts** — GitHub, Bluesky, Mastodon (OAuth, automatic), Reddit, Hacker News, Chess.com, Lichess, RSS/Letterboxd.
  Spotify, Google (YouTube + Calendar), GitHub (device flow) and Facebook use OAuth with a free client ID you create once in
  their developer console (redirect `nexus://oauth/<service>`; Google uses the reversed client-ID scheme). No secrets are needed.

## On-device AI

* **AI Models** downloads GGUF models from Hugging Face with up to 8 parallel connections, resumable 16 MB chunks and
  SHA-256 verification; models can be removed any time. *Import GGUF* and *Add from Hugging Face* accept any compatible model.
* One shared runtime (`AIHub`) serves Chat, Files, Twins, Storybook, Synthesis and Journal; vision models (with `mmproj`)
  look at images, PDF pages and video frames; **Deep** mode runs the AI Council (Apple Intelligence + up to three local models
  + NEXUS analytics) and merges their views.
* Follow-up chat turns reuse the model's KV cache, so only the new message is processed.
