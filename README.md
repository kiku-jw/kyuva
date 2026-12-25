<p align="center">
  <img src="AppStore/Icon/Kyuva-AppIcon-1024.png" width="128" height="128" alt="Kyuva Icon">
</p>

<h1 align="center">Kyuva</h1>

<p align="center">
  <strong>A teleprompter for Mac. Keep your script beside the camera.</strong>
</p>

<p align="center">
  <a href="https://apps.apple.com/app/apple-store/id6804827338?pt=129302835&amp;ct=github&amp;mt=8">Get Kyuva for Mac</a> ·
  <a href="https://kikuai.dev/kyuva/rehearse/">Try a 22-second rehearsal</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <a href="https://kikuai.dev/apps/kyuva/"><img src="AppStore/Screenshots/Mac/en/02-camera-side-prompt.jpg" width="640" alt="Kyuva highlights the current line and dims a pause cue beneath it."></a>
</p>

## Rehearse a one-minute intro

1. Paste your opening lines into Kyuva. Drag the floating window next to your webcam.
2. Set a target duration of one minute. The scroll speed follows the length of your script.
3. Put `[pause]` on its own line. Under **Stage directions**, choose **Dim** to keep the cue visible without giving it the same weight as your script.

Check the capture preview before a call or recording. Kyuva is a regular Mac window and can appear in a screen share. Share just the presentation window when you need to keep notes out of view.

[Rehearse in your browser](https://kikuai.dev/kyuva/rehearse/) with the 43-word sample. At 120 words per minute it takes about 22 seconds. Put each phrase on its own line to choose when the cue changes. Open **Reading view** and select **Mirror text** if you read through teleprompter glass. Press Esc to return to the script.

Choose a language before pasting your own draft. Changing languages clears the text in this tab.

[Deutsch](https://kikuai.dev/kyuva/rehearse/de/) · [Español](https://kikuai.dev/kyuva/rehearse/es/) · [Français](https://kikuai.dev/kyuva/rehearse/fr/) · [Українська](https://kikuai.dev/kyuva/rehearse/uk/)

## Release status

The [Mac App Store download](https://apps.apple.com/app/apple-store/id6804827338?pt=129302835&ct=github&mt=8) is free on macOS 13 or later. Scripts stay on your Mac. No account or subscription is required. The app has no advertising or analytics.

The iPhone and Apple Watch targets below are available as source builds. The watch controls the prompt on its paired iPhone. It cannot control the Mac.

The historical v1.0.0 GitHub attachment is a development build. For a signed Mac download, use the App Store link above.

## Features in this repository

- Mac camera-side overlay with adjustable size, appearance, multi-display cycling, and global shortcuts
- iPhone script editor with local persistence and a distraction-free full-screen prompt
- Fixed-speed, words-per-minute, and target-duration scrolling
- Centered reading cue with progress and remaining-time feedback
- Bracketed stage-direction controls plus text-only mirroring for beam-splitter rigs
- Apple Watch play/pause, start-over, slower, and faster controls through WatchConnectivity
- Development preview: multilingual Voice Follow that advances by recognized script position, selects only locales available on device, and refuses cloud-recognition fallback; on Mac, toggle it from the Teleprompter menu or with `⌃⌥V`
- Plain-text import and sharing on iPhone plus import/export on Mac through system Files, Share, and AirDrop surfaces
- Recoverable local script storage
- No account, cloud sync, analytics, or required network service

## Pro Foundation

Current development source prepares one cross-platform, non-consumable **Kyuva Pro Lifetime** entitlement with a target EU price of `€24.99` and a seven-day local trial. Voice Follow is the first prepared Pro feature.

Commerce is deliberately disabled in source until the App Store Connect product, paid agreements, DSA trader disclosure, review metadata, and a fresh owner approval are all complete. While disabled, Voice Follow remains an open preview for everyone and Kyuva makes no StoreKit product request. The public app has no purchase path yet.

The shared Mac and iPhone Debug schemes use `AppStore/KyuvaPro.storekit` to test the exact lifetime product locally. Run either scheme from Xcode to load the simulated Irish storefront, then use Kyuva's Pro controls to buy or restore without an App Store Connect product or real charge. Profile, Archive, and every Release build remain hard-disabled for commerce.

## Build From Source

```bash
git clone https://github.com/kiku-jw/kyuva.git
cd kyuva
open Kyuva.xcodeproj
```

You can also try:

```bash
swift build
```

Requirements:

- macOS 13.0+
- iOS 17.0+ for the iPhone target
- watchOS 10.0+ for the dependent Watch target
- Xcode 26.6+ for all Apple targets, including the shared Liquid Glass icon
- A compatible Swift 5.9+ toolchain for package tests

[Issue #2](https://github.com/kiku-jw/kyuva/issues/2) documents the original delivery checks for Mac, iPhone and Apple Watch.

## Privacy

Kyuva keeps its core behavior local:

- prompting and script editing happen locally
- scripts are stored in the Mac or iPhone app container
- the Watch exchanges only current prompt state and control commands with the paired iPhone
- optional Voice Follow uses Apple's on-device recognizer only, never a Kyuva speech server
- text transfer happens only when you choose a system file/share action
- Mac build `4` does not open network connections or request network access
- no account is required
- no analytics or tracking are built in

More detail is available in [PRIVACY.md](PRIVACY.md).

## Support

See [SUPPORT.md](SUPPORT.md) for troubleshooting and the privacy-safe issue-reporting path.

## Follow the work

Project notes and new tools: [Telegram](https://t.me/kiku_ai) ·
[LinkedIn](https://www.linkedin.com/in/kiku-jw/) ·
[KikuAI](https://kikuai.dev/)

## License

This repository is released under [AGPL-3.0](LICENSE).

## Forking

Forks are welcome under the project license. Kyuva's narrow focus is simple, local-first prompting across Apple devices.

<!-- author-links:start -->
<p align="center">
  <a href="https://kikuai.dev/"><img src="https://img.shields.io/badge/Website-kikuai.dev-111827?style=for-the-badge&logo=safari&logoColor=white" alt="KikuAI website"></a>
  <a href="https://t.me/kiku_ai"><img src="https://img.shields.io/badge/Telegram-%40kiku__ai-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram @kiku_ai"></a>
  <a href="https://github.com/kiku-jw"><img src="https://img.shields.io/badge/GitHub-%40kiku--jw-181717?style=for-the-badge&logo=github&logoColor=white" alt="GitHub @kiku-jw"></a>
</p>
<p align="center">
  <sub>Follow new projects and updates from <a href="https://github.com/kiku-jw">@kiku-jw</a>.</sub>
</p>
<!-- author-links:end -->
