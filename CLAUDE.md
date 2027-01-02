# CLAUDE.md

This server exposes `AVSpeechSynthesizer`, `AVSpeechUtterance` and `AVSpeechSynthesisVoice` with Apple's names. Its own code validates arguments, bounds size and time, names every object, follows Finder aliases in the folders of an output path and verifies that a file was written. No third-party dependency.

## Data and safety rules

Tests run against `FakeSpeechStore`; `WriteJobTests`, `SpeechEngineTests` and the real-file-system cases of `PathScopeTests` use AVFoundation and a throwaway folder in the temporary directory, with invented buffers, and never speak. Never call `speech_synthesis_speak`, `pause`, `continue` or `stop` on the real synthesizer from a test or a check, and never call `speech_synthesis_request_personal_voice_authorization`: the first makes sound, the second shows a macOS dialog. `speech_synthesis_write` is silent and may be run with invented text into a throwaway folder chosen in the folder panel, deleted afterwards.

## Architecture

- `SpeechStore` is the seam. `SystemSpeechStore` is the only file that touches AVFoundation; everything above it is tested with the fake.
- The folders are the person's choice: `ChosenFolders` opens the panel, keeps the bookmarks and reopens them, and no code or entitlement names one; the sandbox refuses a path outside them. `PathScope` canonicalises and is the only way to a `WriteScopedPath`.
- `WriteJob.claim` creates the output with `O_CREAT | O_EXCL` before anything is synthesized, so an existing name, a refusal by macOS (`EPERM`) and one by the folder's mode (`EACCES`) are told apart at once and a file is never replaced.
- `SpeechEngine` is `@MainActor` and owns the one shared synthesizer for speak, pause, continue, stop. Callbacks of AVSpeechSynthesizer need the main run loop, so nothing may block the main thread, and a synthesizer must stay referenced until its delegate reports `didFinish` or `didCancel`.
- `WriteJob` is one synthesizer, one file. It is the delegate, creates the `AVAudioFile` from the first buffer's format, refuses a change of format, counts frames, and is read back after it closes. `stopSpeaking(at:)` does not stop a writing synthesizer, so a time-limit abandon cannot cancel it.
- The objects of a call are the file in `output_path` and the voice in `voice_identifier` (`SpeechSynthesisTools.declaredObjects`), and each result names what it touched. The text spoken is never an object, a result or a log line; its length is.
- Limits are constants in `ToolCatalog`; schemas interpolate them, `BoundsTests` and `CatalogueTests` hold the schemas to them, and `VersionTests` holds the manifest to the file extensions.

## Apple facts that shaped the code

- SSML ignores `rate` and `pitchMultiplier`; the server drops them and says so.
- `AVSpeechSynthesisVoice(identifier:)` is nil for a voice that is not downloaded; `voice(language:)` is nil for an invalid code.
- `AVAudioFile(forWriting:)` replaces an existing file silently, so the file is claimed first.
- Rate limits are read from `AVSpeechUtteranceMinimumSpeechRate` and its siblings, never hard-coded.
- Enqueuing the same utterance twice raises an Objective-C exception, so each call builds a new one. An IPA range outside the text and a negative delay are validated before AVFoundation sees them.
- Apple's pages for `requestPersonalVoiceAuthorization`, `AVSpeechSynthesizer` and the protected-resources list of Info.plist keys name no Personal Voice usage key, so none is declared. Where the permission is kept is not in Apple's pages either; the text that names it (`Format.personalVoiceSetting`) is not verified.

## Diagnostics

Logs go to stderr through `Diagnostics`. stdout is the JSON-RPC stream: never `print`.
