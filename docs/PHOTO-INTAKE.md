# Add from Photos (experimental)

Take up to three photos of a shelf, box or drawer: Apple Intelligence lists the objects it sees, on the iPhone, and the user reviews them before they are created in Homebox. Nothing leaves the device until the items are added.

The feature is **off by default**: Settings › Experimental › Add from Photos. It then adds a ✨ button next to + in the Items tab.

## Requirements

| Need | Why |
|---|---|
| iOS 27 or later | The on-device model reads images from iOS 27 (`Attachment` of an image in `FoundationModels`). |
| An iPhone that supports Apple Intelligence, with Apple Intelligence turned on | `SystemLanguageModel.default.availability` must be `.available`. |
| A model that can read images | `SystemLanguageModel.default.capabilities.contains(.vision)`. |
| Built with Xcode 27 (Swift 6.4 or later) | The on-device code is behind `#if canImport(FoundationModels) && compiler(>=6.4)`. An older Xcode builds the app without it, and the feature reports "Requires iOS 27 or later". |

`FoundationModels` is weak-linked, so the app still runs on iOS 17 to 26.

The ✨ button shows as soon as the switch is on. When a requirement is missing, the sheet says which one in orange at the top, "Find Items" stays disabled, and the footer under the switch in Settings shows the same text:

| Shown text | `PhotoIntakeAvailability` | What to do |
|---|---|---|
| Photos are analyzed on this iPhone… | `available` | Nothing: it should work. |
| Requires iOS 27 or later. | `needsNewerSystem` | Update iOS, or the build was made with Xcode 26. |
| This iPhone does not support Apple Intelligence. | `deviceNotEligible` | Use an eligible iPhone. |
| Turn on Apple Intelligence… | `appleIntelligenceOff` | iPhone Settings › Apple Intelligence & Siri. |
| Apple Intelligence is still getting ready… | `modelNotReady` | Wait for the model download (Wi-Fi, charging). |
| …cannot read photos yet. | `noImageSupport` | The installed model has no vision capability. |

In demo mode the button also shows when the model is unavailable, and the analysis returns three canned items (`DemoPhotoIntakeAnalyzer`), so the flow can be tried anywhere.

## How it works

| File | Role |
|---|---|
| `SwiftBox/Features/PhotoIntake/PhotoIntakeAnalyzer.swift` | Availability, the analyzer protocol, the on-device analyzer, the demo analyzer, cleaning of the results, system log. |
| `SwiftBox/Features/PhotoIntake/PhotoIntakeModel.swift` | Photos, review rows, item type matching, saving, diagnostics. |
| `SwiftBox/Features/PhotoIntake/PhotoIntakeView.swift` | The sheet: photos, location, Find Items, review, diagnostics. |
| `SwiftBoxTests/PhotoIntakeTests.swift` | Unit tests with a stub analyzer and `MockInventoryAPI`. |
| `scripts/photo-intake-probe.swift` | The same prompt on the Mac, to try photos and prompt changes. |

1. Each photo is resized to 1024 px on its longest side (`PhotoIntake.analysisDimension`).
2. **One request per photo, each in a new `LanguageModelSession`.** The answer is a `@Generable` `PhotoIntakeResponse` (12 items at most), with greedy sampling, so the same photo gives the same answer.
3. The instructions ask for names and descriptions in the app's language (`PhotoIntake.outputLanguage`). The category is always asked in English.
4. `PhotoIntake.cleaned` trims the text, drops empty names, and merges entries with the same name, ignoring case and accents, by adding their quantities.
5. `PhotoIntakeModel.matchType` maps the category to an item type by name: the same name first, then one name containing the other. Otherwise the type stays "Default", and Homebox uses the collection's default item type.
6. On "Add N", each kept row becomes `POST /v1/entities` in the chosen location. When "Attach the photo to each item" is on, the photo it came from is uploaded as the item's main photo. A refused item stops the loop. The rows already created leave the list, and the others stay so the user can try again.

### What we learned about the model (December 2026)

Tested on the Mac (macOS 27.2) with `scripts/photo-intake-probe.swift`:

- **Do not give the model the list of existing categories.** It then invents objects to fill them ("book", "cable" in a kitchen drawer). The app matches the categories itself instead.
- **Do not ask which photo shows an object, and do not send several photos in one request.** With a `photoNumber` field, the model looped on a single object ("couteau" 15 times). One photo per request fixed it.
- Without "Group identical objects… Never repeat an entry" and the `maximumCount`, it repeats entries. It still lists identical objects one by one ("spoon" 7 times), which is why the app adds up their quantities.
- One small photo takes 4 to 9 s on an M-series Mac. Expect about as long on an iPhone, for each photo.

## Debugging on the iPhone

### 1. The Diagnostics section

After each analysis, the sheet shows a **Diagnostics** section at the bottom (tap it to open). It is plain text, so you can select it or tap **Copy Diagnostics** and paste it into an issue or a message:

```
SwiftBox 1.1.0 (12)
iOS 27.2, iPhone17,1
Date: 2026-12-09T08:12:03Z
Analyzer: OnDevicePhotoIntakeAnalyzer, availability: available, language: French
Photos: 2 [1024×768, 768×1024]
Duration: 9.8 sec
Items: 14 returned, 6 kept
- 1 × Ciseaux | Tools | photo 1 | Manche rouge
- …
Error: guardrailViolation(…)          ← only when the analysis failed
```

- **Items: N returned, M kept**: the model's raw answer, then what is left after merging. A big difference means the model looped.
- **Error**: the model's own error, when the user only saw a short message. `guardrailViolation` and `refusal` mean the model refused the photo. `exceededContextWindowSize` means too much for one request. `unsupportedLanguageOrLocale` means the app's language is not supported. `assetsUnavailable` means the model is not downloaded.
- The raw lines list every entry the model returned, before merging, with the photo it came from.

The report contains the names of the objects in the photos. Nothing is sent unless you paste it somewhere.

### 2. The system log (Console.app)

1. Connect the iPhone to the Mac and open **Console.app**. Select the iPhone and click **Start**.
2. Filter on `subsystem:app.swiftbox.ios category:PhotoIntake`.
3. To see the per-item lines, turn on **Action › Include Info Messages** and **Include Debug Messages**.

What is logged:

| Level | Message |
|---|---|
| info | `Analyzing N photo(s) [sizes] in <language>` |
| info | `Photo i: N item(s)`, then `Model returned N item(s)` |
| info | `Analysis finished in X sec: N returned, M kept` |
| debug | `× quantity <name> [category] photo i` (the name shows as `<private>`) |
| error | `Model unavailable: <reason>`, `Generation failed: <error>`, `Analysis failed: <error>` |

Counts, sizes, timings and errors are public. Object names stay `<private>` in the log: use the Diagnostics section to see them.

For the app running in the simulator, the same stream from the terminal:

```bash
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "app.swiftbox.ios" AND category == "PhotoIntake"'
```

### 3. Reproducing on the Mac

To check a photo or a prompt change without installing the app:

```bash
swiftc -o /tmp/photo-intake-probe scripts/photo-intake-probe.swift
/tmp/photo-intake-probe --language French photo1.jpg photo2.jpg
```

It prints the availability, the photo sizes, every raw entry and the duration. It needs macOS 27 with Apple Intelligence turned on. **Keep its instructions, prompt and guides identical to `OnDevicePhotoIntakeAnalyzer`**, or the results will not match the app.

AirDrop a photo from the iPhone to the Mac to reproduce exactly what the app saw. The app resizes to 1024 px, and so does the script.

### 4. In the simulator

The simulator uses the Mac's Apple Intelligence when the Mac has it. Launch in demo mode with the switch already on:

```bash
xcrun simctl launch booted app.swiftbox.ios -demo -experimental.photoIntake YES
```

Without Apple Intelligence on the Mac, demo mode falls back to the canned items.

## Known limits

- Small objects and cluttered photos: the model misses some, or names them vaguely ("container"). The review step is there for that.
- Descriptions can be wrong ("plastic" for metal cutlery).
- No cropping: each item gets the whole photo it came from.
- Item types are matched by name only, from the English category. A French type name like "Outils" matches only when the model's category contains it.
- At most 3 photos, analyzed one after the other.
