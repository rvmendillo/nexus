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
