<div align="center">

```
 ____  _____ ____  _____ _  _______ ___ _____
|  _ \| ____|  _ \| ____| |/ /_   _|_ _|  ___|
| | | |  _| | | | |  _| | ' /  | |  | || |_
| |_| | |___| |_| | |___| . \  | |  | ||  _|
|____/|_____|____/|_____|_|\_\ |_| |___|_|
```

### A detective game for the small breaks in your day.

![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-black)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue)
![Status](https://img.shields.io/badge/App%20Store-Live-brightgreen)

[**Download on the App Store**](https://apps.apple.com/tr/app/id6842101736)

</div>

## 🔍 About

Dedektif (Turkish for "detective") is a mystery puzzle game built entirely with **SwiftUI**. Every case opens with an illustrated crime scene photo. Players tap details in the scene, question suspects and examine locations, then accuse the culprit with the one piece of evidence that ties them to the crime. Each action costs a move, and moves refill over time, so a case is played a few minutes at a time across the day.

<p align="center">
  <img src="Screenshots/home.png" width="180" />
  <img src="Screenshots/case.png" width="180" />
  <img src="Screenshots/suspects.png" width="180" />
  <img src="Screenshots/notebook.png" width="180" />
</p>

## ✨ Features

### Core Gameplay
- **20 handwritten cases** across Turkey, from an Istanbul waterside mansion to Cappadocia, the Eastern Express and the Grand Bazaar
- **75 suspects and 312 clues**, in three kinds: crime scene details, examined locations and suspect statements that unlock in order
- **Move system:** up to 5 moves, one refilling every 15 minutes, with an optional notification when a move is ready
- **Accusations:** pick a suspect and the key evidence; two wrong accusations and the case goes cold
- **Ranks** per case, based on how few moves the solution took
- Cases unlock one after another

### 🗂️ Detective's Notebook
- Every clue is saved with its move number and time
- Filter by kind, full-text search, suspect marks (Suspect / Unsure / Cleared) and personal notes
- **Hunch:** a hint that points to the most important clue the player hasn't found yet, without naming the culprit

### 👥 Team Cases
- 2–4 friends solve the same case through **Game Center turn-based matches**
- Each turn gives 2 actions; players leave theories on a shared team board and pass the turn
- Accusations are proposed by one player and need every teammate's approval
- **No server needed:** the whole case state travels as Codable match data

### Progression & Polish
- Case archive with stats, and iCloud backup of progress and archive
- Home Screen and Lock Screen **widgets** showing the active case and the next move
- Shareable result card (without spoilers)
- Original background music, haptics, onboarding
- Turkish and English localization, including all 20 cases

## 🏗️ Architecture

```
Dedektif/
├── Engine/            # Game logic, storage, sync and team sessions
├── Models/            # Case files, game state, team state, archive entries
├── Views/             # SwiftUI screens, data-driven scene renderer
├── Support/           # Ads, music, localization, widget bridge
├── Resources/         # Case content (JSON, TR/EN), music, strings
└── DedektifWidget/    # WidgetKit extension
```

**Key patterns**
- `@Observable` models on the main actor, injected through the SwiftUI environment
- `EnergyEngine`: a pure, clock-driven move/refill system that is fully unit-testable
- `GameStore` owns one case's state and its rules; storage sits behind a protocol, so tests run in memory
- **Data-driven scenes:** each crime scene is described in JSON and drawn at runtime from a library of 48 vector props, so no case needs bitmap art
- Case content is generated and validated by a build script (unique ids, hotspot layout, statement order, at least two key clues per case)
- iCloud sync through `NSUbiquitousKeyValueStore` with a merge rule that never loses progress
- Team cases store a Codable `CoopState` as `GKTurnBasedMatch` match data

## 🛠️ Tech Stack

| | |
|---|---|
| Language | Swift 5.9 |
| UI | SwiftUI, Observation |
| Team play | Game Center (turn-based matches, no server) |
| Persistence | UserDefaults, iCloud key-value store, App Group |
| Widgets | WidgetKit |
| Ads | Google AdMob (interstitial, rewarded), UMP, App Tracking Transparency |
| Minimum | iOS 17 |

## 🗺️ Roadmap

- [x] App Store launch
- [x] Team cases (Game Center)
- [x] Widgets
- [x] English localization
- [ ] New case packs

## 👨‍💻 Developer

**Yunus Emre Altınel** · iOS developer

## 📄 License

Proprietary. All rights reserved. The code in this repository may not be copied, modified or redistributed.

---

<div align="center">Built with ♥ in Swift · Designed for armchair detectives</div>
