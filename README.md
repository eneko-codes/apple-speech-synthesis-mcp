# apple-speech-synthesis-mcp

A local MCP server, written in Swift, that exposes Apple's speech synthesis (`AVSpeechSynthesizer`, `AVSpeechUtterance`, `AVSpeechSynthesisVoice` in AVFoundation) with Apple's own names. It runs on this Mac, inside the App Sandbox, with no network and no third-party dependency. Each of its 8 tools is a permission switch in Claude.

## Tools

| Tool | Effect | Apple symbols |
|---|---|---|
| `speech_synthesis_status` | read | `isSpeaking`, `isPaused`, `personalVoiceAuthorizationStatus`, `speechVoices()`, `currentLanguageCode()`, the speech-rate constants |
| `speech_synthesis_list_voices` | read | `speechVoices()`: identifier, name, language, quality, gender, `voiceTraits`, `audioFileSettings` |
| `speech_synthesis_speak` | create, audible | `AVSpeechUtterance` (string, attributed string with `AVSpeechSynthesisIPANotationAttribute`, or `ssmlRepresentation`), `voice(identifier:)`, `voice(language:)`, `rate`, `pitchMultiplier`, `volume`, `preUtteranceDelay`, `postUtteranceDelay`, `prefersAssistiveTechnologySettings`, `speak(_:)` |
| `speech_synthesis_pause` | update | `pauseSpeaking(at:)` with `AVSpeechBoundary` |
| `speech_synthesis_continue` | update | `continueSpeaking()` |
| `speech_synthesis_stop` | update | `stopSpeaking(at:)` with `AVSpeechBoundary` |
| `speech_synthesis_write` | create | `write(_:toBufferCallback:toMarkerCallback:)`, `AVAudioFile`, `AVSpeechSynthesisMarker` |
| `speech_synthesis_request_personal_voice_authorization` | update, asks macOS | `requestPersonalVoiceAuthorization()` |

Each tool is its own permission switch in Claude's settings. `speak`, `pause`, `continue` and `stop` act on one shared synthesizer and are audible to whoever is at the Mac; `write` plays nothing.

## What it can reach

The server runs inside the macOS App Sandbox, and the sandbox, not the server's own code, decides which files it can reach. It has no setting for folders.

- It reads no file of yours, apart from a Finder alias in `output_path`, and has no read entitlement.
- It creates new files only in `~/Downloads`, through the standard entitlement `com.apple.security.files.downloads.read-write`, and its log.
- It never overwrites or deletes a file it did not make in the same call, has no network entitlement and sends no Apple event.
- A folder of `output_path` that is a Finder alias is followed to the original, and the result says so. An alias whose original is gone or cannot be read fails the call, and an alias at the name of the output is never followed.

The permission macOS asks for is the Files & Folders one, the first time a write reaches `~/Downloads`. If the answer was no, turn the folder on under System Settings → Privacy & Security → Files & Folders → `apple-speech-synthesis-mcp` (add the server with + first if it is not listed); it takes effect at once. Before macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk. An error says which of two things refused: macOS (the sandbox or the privacy permission) or the folder's own permissions, where System Settings is not the fix. `speech_synthesis_status` opens nothing, so it never shows a permission dialog.

## Writing files

`speech_synthesis_write` synthesizes with a synthesizer of its own and writes the voice's linear PCM to a new file. The extension chooses the container: `.wav`, `.caf`, `.aiff`, `.aif`, `.aifc`, `.au` or `.w64`. `output_path` must be inside `~/Downloads` and nothing may exist at it: the file is created exclusively before synthesis starts, so a taken name or a refusal comes back at once, and nothing is overwritten. The result is read back after the file is closed, and a call that fails removes the partial file it made.

SSML that switches between voices of different audio formats cannot go into one file and is refused. Another format (MP3, AAC, FLAC) is a conversion for another server: pass the path on.

`include_markers` returns the word, sentence, paragraph, phoneme and bookmark markers, with `limit` and `offset`. The synthesizer reports them while it synthesizes, so a later page is produced by writing again to a new path.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-speech-synthesis-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the name and identifier of each voice and file named in the call, or the length of an utterance in UTF-16 code units (names cut to 60 characters), how many there were, the outcome, the kind of error and the duration. It never holds the text spoken or its SSML. A voice is named by its name and language beside its identifier.

## Why writing once did not finish

A trial of `write(_:toBufferCallback:)` in a sandboxed process had not finished after 45 seconds. Measured on this Mac with a signed, sandboxed probe, the cause is the delivery of the callbacks, not the sandbox, the voice or the final buffer:

- With the main thread blocked (a synchronous wait on the call), no buffer and no `didFinish` ever arrived. The same happened when the call was made from a background thread and the main thread then blocked.
- Releasing the synthesizer before the speech ended also delivered nothing.
- With the main run loop serviced, the same call finished in under a second, with or without a sandbox, on a main or a background thread.

The server therefore keeps one synthesizer per write alive until its delegate reports `didFinish` or `didCancel`, starts it on the main actor, and never blocks the main thread. There is no final empty buffer on this system: the end is the delegate callback. `stopSpeaking(at:)` does not stop a synthesizer that is writing (it returns false), so a call that passes its time limit is abandoned, not stopped. The longest text, 20000 characters, took 25 to 41 seconds with three writes in parallel.

## Personal Voice

`speech_synthesis_status` reports `personalVoiceAuthorizationStatus` without asking and, unless it is authorized, says where it is allowed: System Settings → Accessibility → Personal Voice, under Allow Apps to Request to Use Personal Voice. `speech_synthesis_request_personal_voice_authorization` makes macOS show its own dialog the first time. Personal voices appear in `speech_synthesis_list_voices` only once authorized. Apple's pages for the request, for `AVSpeechSynthesizer` and for the Info.plist keys of protected resources name no Personal Voice usage key, so none is declared; that settings path is not on Apple's pages either and was not checked on this Mac.

## Install

```bash
MCPB_SIGN_IDENTITY="Developer ID Application: …" ./scripts/pack.sh
open dist/apple-speech-synthesis-mcp.mcpb
```

Opening the file with Claude installs it. The script builds for Apple silicon, signs with `Resources/entitlements.plist`, checks the sandbox and the tools, and copies the drawing in `Resources/icon.png`, made with Icon Composer from `Resources/icon.icon`, into the package.

## Known limits

- **Run against the packed server, which was signed with a Developer ID and sandboxed:** `initialize`, `tools/list`, a call with an argument the tool does not list, a wrong type, a wrong extension and a write outside `~/Downloads`, which macOS refused with the sandbox's own error before anything was synthesized.
- **Not run:** a write into `~/Downloads` on the packed server (it would show the macOS permission dialog and leave a file), so `com.apple.security.files.downloads.read-write` was not seen working; `speech_synthesis_speak`, and `pause`, `continue` and `stop` while something is speaking, which make sound; `speech_synthesis_request_personal_voice_authorization`, which shows a dialog; any personal voice. They are written against the documented interface.
- Apple documents no limit on the length of a text. This server refuses more than 20000 characters per call so that a call finishes within its time limit. `outputChannels`, `usesApplicationAudioSession` and `mixToTelephonyUplink` do not exist on macOS and are not exposed. The delegate's `willSpeakRange` and `willSpeakMarker` events are not exposed: no tool could return them without keeping state of its own.

## Development

```bash
swift build --build-tests
swift test
```

Tests run against an in-memory store and never speak. The write job, the path checks and the utterance construction also run against AVFoundation itself, on invented audio buffers and a throwaway folder in the temporary directory that each test deletes. Minimum macOS 27.0, Apple silicon only, Xcode 27.2 or later to build.

Not affiliated with or endorsed by Apple Inc.
