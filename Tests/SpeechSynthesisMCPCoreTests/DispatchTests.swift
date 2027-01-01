import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Dispatch")
struct DispatchTests {

    private func tools(
        _ store: FakeSpeechStore = FakeSpeechStore(), timeout: Duration = .seconds(5)
    ) -> SpeechSynthesisTools {
        SpeechSynthesisTools(store: store, timeout: timeout)
    }

    private func output(
        _ tools: SpeechSynthesisTools, _ name: String, _ arguments: [String: Value] = [:]
    ) async -> ToolOutput {
        await tools.handle(ToolCall(name: name, arguments: arguments))
    }

    private func call(
        _ tools: SpeechSynthesisTools, _ name: String, _ arguments: [String: Value] = [:]
    ) async -> (text: String, isError: Bool) {
        let output = await tools.handle(ToolCall(name: name, arguments: arguments))
        guard case .text(let text) = output.content.first else { return ("", output.isError) }
        return (text, output.isError)
    }

    @Test("Status reports the synthesizer, the authorization and the folders")
    func status() async {
        let store = FakeSpeechStore()
        store.speaking = SynthesizerState(isSpeaking: true, isPaused: true)
        let result = await call(tools(store), ToolCatalog.statusName)
        #expect(!result.isError)
        #expect(result.text.contains("isSpeaking: true"))
        #expect(result.text.contains("isPaused: true"))
        #expect(result.text.contains("personalVoiceAuthorizationStatus: notDetermined"))
        #expect(result.text.contains("voices: 5"))
        #expect(result.text.contains("No folder is chosen yet"))
        #expect(result.text.contains("speech_synthesis_choose_folder"))
        let report = Format.StatusReport(
            state: store.speaking, authorization: .notDetermined, voiceCount: 5, languageCode: "en-US",
            rates: store.rateBounds(), binaryPath: "/b")
        let chosen = Format().status(report, folders: ChosenFolders(paths: ["/Users/user/Work"], canWrite: true))
        #expect(chosen.contains("the folders the person chose: /Users/user/Work."))
    }

    @Test("Voices are ordered by language, name and identifier, and filtered")
    func voices() async {
        let all = await call(tools(), ToolCatalog.listVoicesName)
        let lines = all.text.split(separator: "\n").map(String.init)
        #expect(lines.count == 5)
        #expect(lines.first?.hasPrefix("com.example.voice.en-GB.Bravo") == true)
        let british = await call(tools(), ToolCatalog.listVoicesName, ["language": "EN-gb"])
        #expect(british.text.split(separator: "\n").count == 2)
        let premium = await call(tools(), ToolCatalog.listVoicesName, ["quality": "premium"])
        #expect(premium.text.contains("Charlie"))
        let personal = await call(tools(), ToolCatalog.listVoicesName, ["trait": "isPersonalVoice"])
        #expect(personal.text.contains("Echo") && !personal.text.contains("Delta"))
        let none = await call(tools(), ToolCatalog.listVoicesName, ["language": "ja"])
        #expect(none.text.hasPrefix("No voice matches the filters."))
    }

    @Test("The second page starts where the first ended")
    func paging() async {
        let first = await call(tools(), ToolCatalog.listVoicesName, ["limit": 2])
        #expect(first.text.hasPrefix("Showing 1–2 of 5 voices. Pass offset=2 for the next page."))
        let second = await call(tools(), ToolCatalog.listVoicesName, ["limit": 2, "offset": 2])
        #expect(second.text.hasPrefix("Showing 3–4 of 5 voices. Pass offset=4 for the next page."))
        let last = await call(tools(), ToolCatalog.listVoicesName, ["limit": 2, "offset": 4])
        #expect(last.text.hasPrefix("Showing 5–5 of 5 voices. That is all."))
    }

    @Test("A limit outside its range is moved and reported")
    func limitMoved() async {
        let result = await call(tools(), ToolCatalog.listVoicesName, ["limit": 5000])
        #expect(result.text.hasPrefix("limit=5000 is outside 1–100; 100 was used."))
    }

    @Test("An enumeration outside its values is refused with the values")
    func badEnumeration() async {
        let result = await call(tools(), ToolCatalog.listVoicesName, ["quality": "superb"])
        #expect(result.isError)
        #expect(result.text.contains("default, enhanced, premium"))
    }

    @Test("Speak queues one utterance with every property it was given")
    func speak() async {
        let store = FakeSpeechStore()
        let result = await call(
            tools(store), ToolCatalog.speakName,
            [
                "text": "Hello", "voice_identifier": "com.example.voice.en-US.Alpha", "rate": 0.4,
                "pitch_multiplier": 1.5, "volume": 0.5, "pre_utterance_delay": 1,
                "post_utterance_delay": 2, "prefers_assistive_technology_settings": true,
            ])
        #expect(!result.isError)
        #expect(result.text.hasPrefix("Queued an utterance of 5 UTF-16 code units, to be spoken through this Mac's speakers with the voice Alpha (en-US)"))
        #expect(result.text.hasSuffix("isSpeaking=true isPaused=false"))
        let spoken = store.recorded.withLock { $0.spoken }
        #expect(
            spoken == [
                UtteranceRequest(
                    text: .plain("Hello", pronunciations: []),
                    voice: VoiceSelection(identifier: "com.example.voice.en-US.Alpha"), rate: 0.4,
                    pitchMultiplier: 1.5, volume: 0.5, preUtteranceDelay: 1, postUtteranceDelay: 2,
                    prefersAssistiveTechnologySettings: true)
            ])
    }

    @Test("Quantities outside their range are moved and each is reported")
    func quantitiesMoved() async {
        let store = FakeSpeechStore()
        let result = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "Hi", "rate": 3, "pitch_multiplier": 0.1, "volume": 2, "pre_utterance_delay": 999])
        #expect(result.text.contains("rate=3.0 is outside 0.0–1.0; 1.0 was used."))
        #expect(result.text.contains("pitch_multiplier=0.1 is outside 0.5–2.0; 0.5 was used."))
        #expect(result.text.contains("volume=2.0 is outside 0.0–1.0; 1.0 was used."))
        #expect(result.text.contains("pre_utterance_delay=999.0 is outside 0.0–60.0; 60.0 was used."))
        let spoken = store.recorded.withLock { $0.spoken }
        #expect(spoken.first?.rate == 1 && spoken.first?.volume == 1)
    }

    @Test("SSML ignores rate and pitch, and says so")
    func ssml() async {
        let store = FakeSpeechStore()
        let result = await call(
            tools(store), ToolCatalog.speakName,
            ["ssml": "<speak>Hi</speak>", "rate": 0.2, "pitch_multiplier": 1.2, "volume": 0.3])
        #expect(result.text.contains("rate does not apply to ssml and was ignored."))
        #expect(result.text.contains("pitch_multiplier does not apply to ssml and was ignored."))
        let spoken = store.recorded.withLock { $0.spoken }
        #expect(spoken.first?.text == .ssml("<speak>Hi</speak>"))
        #expect(spoken.first?.rate == nil && spoken.first?.pitchMultiplier == nil)
        #expect(spoken.first?.volume == 0.3)
    }

    @Test("Text and ssml are exactly one of two")
    func oneOfTwo() async {
        let neither = await call(tools(), ToolCatalog.speakName)
        #expect(neither.isError && neither.text.contains("give text or ssml"))
        let both = await call(tools(), ToolCatalog.speakName, ["text": "a", "ssml": "<speak>a</speak>"])
        #expect(both.isError && both.text.contains("not both"))
    }

    @Test("A voice is an identifier or a language, not both")
    func oneVoice() async {
        let result = await call(
            tools(), ToolCatalog.speakName,
            ["text": "a", "voice_identifier": "x", "voice_language": "en-US"])
        #expect(result.isError && result.text.contains("not both"))
    }

    @Test("The longest text is accepted and one more character is refused")
    func longestText() async {
        let store = FakeSpeechStore()
        let exact = await call(
            tools(store), ToolCatalog.speakName,
            ["text": .string(String(repeating: "a", count: ToolCatalog.longestText))])
        #expect(!exact.isError)
        let over = await call(
            tools(store), ToolCatalog.speakName,
            ["text": .string(String(repeating: "a", count: ToolCatalog.longestText + 1))])
        #expect(over.isError && over.text.contains("the most is \(ToolCatalog.longestText)"))
    }

    @Test("Pronunciations are checked against the text before they reach AVFoundation")
    func pronunciations() async {
        let store = FakeSpeechStore()
        let good = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "abc", "pronunciations": [["location": 1, "length": 2, "ipa": "bi"]]])
        #expect(!good.isError)
        let spoken = store.recorded.withLock { $0.spoken }
        #expect(
            spoken.first?.text
                == .plain("abc", pronunciations: [Pronunciation(location: 1, length: 2, ipa: "bi")]))
        let past = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "abc", "pronunciations": [["location": 2, "length": 2, "ipa": "bi"]]])
        #expect(past.isError && past.text.contains("past the 3 UTF-16 code units"))
        let withSSML = await call(
            tools(store), ToolCatalog.speakName,
            ["ssml": "<speak>a</speak>", "pronunciations": [["location": 0, "length": 1, "ipa": "a"]]])
        #expect(withSSML.isError)
        let extra = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "abc", "pronunciations": [["location": 0, "length": 1, "ipa": "a", "x": 1]]])
        #expect(extra.isError && extra.text.contains("in pronunciations entry 0"))
        let negative = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "abc", "pronunciations": [["location": -1, "length": 1, "ipa": "a"]]])
        #expect(negative.isError)
    }

    @Test("Pause, continue and stop reach the store with their boundary")
    func controls() async {
        let store = FakeSpeechStore()
        let tools = tools(store)
        let paused = await call(tools, ToolCatalog.pauseName, ["boundary": "word"])
        #expect(paused.text == "pause: the synthesizer succeeded. isSpeaking=true isPaused=true")
        _ = await call(tools, ToolCatalog.continueName)
        let stopped = await call(tools, ToolCatalog.stopName)
        #expect(
            stopped.text == "stop: the synthesizer reported failure. isSpeaking=false isPaused=false")
        #expect(store.recorded.withLock { $0.controls } == ["pause word", "continue", "stop immediate"])
    }

    @Test("Requesting authorization returns the status macOS gave")
    func authorization() async {
        let result = await call(tools(), ToolCatalog.requestPersonalVoiceAuthorizationName)
        #expect(result.text.hasPrefix("personalVoiceAuthorizationStatus=authorized"))
    }

    @Test("Write refuses a wrong extension, a taken name and a missing folder")
    func writeRefusals() async {
        let store = FakeSpeechStore()
        store.existing = ["/out/taken.wav"]
        store.missingFolders = ["/out/missing"]
        let tools = tools(store)
        let wrong = await call(
            tools, ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.mp3"])
        #expect(wrong.isError && wrong.text.contains(".wav, .caf"))
        let bare = await call(tools, ToolCatalog.writeName, ["text": "a", "output_path": "/out/a"])
        #expect(bare.isError && bare.text.contains("no extension"))
        let taken = await call(
            tools, ToolCatalog.writeName, ["text": "a", "output_path": "/out/taken.wav"])
        #expect(taken.isError && taken.text.contains("never overwrites"))
        let missing = await call(
            tools, ToolCatalog.writeName, ["text": "a", "output_path": "/out/missing/a.wav"])
        #expect(missing.isError && missing.text.contains("does not exist"))
        #expect(store.recorded.withLock { $0.written.isEmpty })
    }

    @Test("Write accepts an uppercase extension")
    func uppercaseExtension() async {
        let result = await call(
            tools(), ToolCatalog.writeName, ["text": "a", "output_path": "/out/A.WAV"])
        #expect(!result.isError)
    }

    @Test("Write returns the receipt of the file")
    func writeReceipt() async {
        let store = FakeSpeechStore()
        let result = await call(
            tools(store), ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.caf"])
        #expect(result.text.contains("path: /out/a.caf"))
        #expect(result.text.contains("duration: 1.000 s"))
        #expect(result.text.contains("frames: 22050"))
        #expect(!result.text.contains("markers"))
        #expect(store.recorded.withLock { $0.written.first?.markers } == nil)
    }

    @Test("limit and offset page markers only with include_markers")
    func markerArguments() async {
        let refused = await call(
            tools(), ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.wav", "limit": 5])
        #expect(refused.isError && refused.text.contains("include_markers=true"))
        let store = FakeSpeechStore()
        store.writeResult = .success(
            WriteReceipt(
                path: "/out/a.wav", frames: 100, sampleRate: 100, channels: 1, bytes: 400,
                markerTotal: 7,
                markers: [
                    SpeechMarker(
                        kind: "word", byteSampleOffset: 0, location: 0, length: 5, bookmarkName: "",
                        phoneme: ""),
                    SpeechMarker(
                        kind: "bookmark", byteSampleOffset: 9, location: 0, length: 0,
                        bookmarkName: "here", phoneme: ""),
                ]))
        let result = await call(
            tools(store), ToolCatalog.writeName,
            ["text": "a", "output_path": "/out/a.wav", "include_markers": true, "limit": 2, "offset": 3])
        #expect(result.text.hasPrefix("Showing 4–5 of 7 markers. Pass offset=5 for the next page."))
        #expect(result.text.contains("word | byteSampleOffset=0 | range=0+5"))
        #expect(result.text.contains("bookmark | byteSampleOffset=9 | range=0+0 | bookmark=here"))
        #expect(
            store.recorded.withLock { $0.written.first?.markers } == MarkerWindow(offset: 3, limit: 2))
    }

    @Test("A store failure is reported as an error")
    func writeFailure() async {
        let store = FakeSpeechStore()
        store.writeResult = .failure(ToolError.formatChanged(path: "/out/a.wav"))
        let result = await call(
            tools(store), ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.wav"])
        #expect(result.isError && result.text.contains("changed its audio format"))
    }

    @Test("An unknown tool and an unlisted argument are refused")
    func unknown() async {
        let tool = await call(tools(), "speech_synthesis_sing")
        #expect(tool.isError && tool.text.contains("not a tool"))
        let argument = await call(tools(), ToolCatalog.stopName, ["force": true])
        #expect(argument.isError && argument.text.contains("It accepts: boundary."))
    }

    @Test("A call that passes the limit is abandoned and says what may still happen")
    func timeout() async {
        let store = FakeSpeechStore()
        store.speakDelay = .seconds(5)
        let result = await call(
            tools(store, timeout: .milliseconds(100)), ToolCatalog.speakName, ["text": "a"])
        #expect(result.isError)
        #expect(result.text.contains("may still have been queued"))
        #expect(SpeechSynthesisTools.timeoutKind(ToolCatalog.writeName) == .writesFile)
        #expect(SpeechSynthesisTools.timeoutKind(ToolCatalog.statusName) == .reads)
        #expect(
            SpeechSynthesisTools.timeoutKind(ToolCatalog.requestPersonalVoiceAuthorizationName)
                == .asksPermission)
        for name in [ToolCatalog.pauseName, ToolCatalog.continueName, ToolCatalog.stopName] {
            #expect(SpeechSynthesisTools.timeoutKind(name) == .controls)
        }
        #expect(ToolError.timedOut(seconds: 150, kind: .controls).message.contains("may still happen"))
    }

    @Test("The marker notice says where the page sits and how to reach the rest")
    func markerNotice() async {
        let store = FakeSpeechStore()
        store.writeResult = .success(
            WriteReceipt(
                path: "/out/a.wav", frames: 100, sampleRate: 100, channels: 1, bytes: 400,
                markerTotal: 3, markers: []))
        let past = await call(
            tools(store), ToolCatalog.writeName,
            ["text": "a", "output_path": "/out/a.wav", "include_markers": true, "offset": 10_000_001])
        #expect(past.text.hasPrefix("offset=10000001 is outside 0–10000000; 10000000 was used."))
        #expect(past.text.contains("Showing 0 of 3 markers: offset=10000000 is past the end."))
        #expect(past.text.contains("A later page needs the text synthesized again, to a new output_path."))
        let limited = await call(
            tools(store), ToolCatalog.writeName,
            ["text": "a", "output_path": "/out/b.wav", "include_markers": true, "limit": 201])
        #expect(limited.text.hasPrefix("limit=201 is outside 1–200; 200 was used."))
        #expect(
            store.recorded.withLock { $0.written.last?.markers }
                == MarkerWindow(offset: 0, limit: 200))
    }

    @Test("Text keeps its leading whitespace so that pronunciation offsets stay where the caller put them")
    func untrimmedText() async {
        let store = FakeSpeechStore()
        let result = await call(
            tools(store), ToolCatalog.speakName,
            ["text": "  ab", "pronunciations": [["location": 2, "length": 2, "ipa": "a"]]])
        #expect(!result.isError)
        #expect(
            store.recorded.withLock { $0.spoken.first?.text }
                == .plain("  ab", pronunciations: [Pronunciation(location: 2, length: 2, ipa: "a")]))
        let blank = await call(tools(store), ToolCatalog.speakName, ["text": "   "])
        #expect(blank.isError)
    }

    @Test("Text is bounded in UTF-16 code units, the unit of its pronunciation offsets")
    func utf16Bound() async {
        let over = String(repeating: "\u{1F600}", count: ToolCatalog.longestText / 2 + 1)
        let result = await call(tools(), ToolCatalog.speakName, ["text": .string(over)])
        #expect(result.isError && result.text.contains("UTF-16 code units"))
    }

    @Test("An error that is not ours is reported by domain and code, never by its description")
    func systemFailure() async {
        let store = FakeSpeechStore()
        store.writeResult = .failure(
            NSError(
                domain: "com.example", code: 7,
                userInfo: [NSLocalizedDescriptionKey: "a description that must not be shown"]))
        let result = await call(
            tools(store), ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.wav"])
        #expect(result.isError)
        #expect(result.text == "The system returned an error: com.example code 7.")
    }

    @Test("Status points to the authorization request only while it is undetermined")
    func statusAuthorizationHint() async {
        let store = FakeSpeechStore()
        let undetermined = await call(tools(store), ToolCatalog.statusName)
        #expect(undetermined.text.contains(ToolCatalog.requestPersonalVoiceAuthorizationName))
        store.authorization = .denied
        let denied = await call(tools(store), ToolCatalog.statusName)
        #expect(denied.text.contains("personalVoiceAuthorizationStatus: denied"))
        #expect(!denied.text.contains(ToolCatalog.requestPersonalVoiceAuthorizationName))
    }

    @Test("Status says where Personal Voice is allowed, for every state but authorized")
    func statusNamesThePersonalVoiceSetting() async {
        let store = FakeSpeechStore()
        for state in [PersonalVoiceAuthorization.notDetermined, .denied] {
            store.authorization = state
            let result = await call(tools(store), ToolCatalog.statusName)
            #expect(result.text.contains("System Settings → Accessibility → Personal Voice"), "\(state)")
        }
        store.authorization = .authorized
        #expect(!(await call(tools(store), ToolCatalog.statusName).text.contains("Accessibility")))
        let refused = await call(tools(store), ToolCatalog.statusName, ["limit": 5])
        #expect(refused.isError)
    }

    @Test("The request for Personal Voice answers with where it is allowed")
    func requestNamesTheSetting() async {
        let result = await call(tools(), ToolCatalog.requestPersonalVoiceAuthorizationName)
        #expect(result.text.contains("personalVoiceAuthorizationStatus=authorized"))
        let store = FakeSpeechStore()
        #expect(Format.authorizationAdvice(.denied).contains("Allow Apps to Request to Use Personal Voice"))
        #expect(store.recorded.withLock { $0.controls.isEmpty })
    }

    @Test("A speak receipt gives the length of the text and the voice, never the text, and names both as objects")
    func speakReceipt() async {
        let result = await output(
            tools(), ToolCatalog.speakName,
            ["text": "a secret sentence", "voice_identifier": "com.example.voice.en-GB.Bravo"])
        #expect(!result.isError)
        #expect(!result.text.contains("secret"))
        #expect(result.text.contains("utterance of 17 UTF-16 code units"))
        #expect(result.text.contains("the voice Bravo (en-GB) (com.example.voice.en-GB.Bravo)"))
        #expect(result.objects.map(\.name) == ["utterance of 17 UTF-16 code units", "Bravo (en-GB)"])
        #expect(!result.objects.map { "\($0.name)\($0.identifier ?? "")" }.joined().contains("secret"))
    }

    @Test("A voice is named beside its identifier in a listing, and a write names its file and voice")
    func namedObjects() async {
        let listed = await output(tools(), ToolCatalog.listVoicesName, ["language": "es"])
        #expect(listed.objects == [TouchedObject(name: "Delta (es-ES)", identifier: "com.example.voice.es-ES.Delta")])
        let written = await output(
            tools(), ToolCatalog.writeName,
            ["text": "a", "output_path": "/out/a.wav", "voice_language": "es-ES"])
        #expect(written.objects == [TouchedObject(name: "a.wav", identifier: "/out/a.wav")])
        #expect(written.text.contains("text: 1 UTF-16 code units, spoken with the best voice for es-ES"))
        let failed = await output(
            tools(), ToolCatalog.writeName, ["text": "a", "output_path": "/out/a.xyz"])
        #expect(failed.failure == "ToolError.unsupportedExtension")
        #expect(failed.objects == [TouchedObject(name: "a.xyz", identifier: "/out/a.xyz")])
        let control = await output(tools(), ToolCatalog.stopName)
        #expect(control.objects == [TouchedObject(name: "shared speech synthesizer")])
    }

    @Test("Every tool refuses an argument it does not list")
    func everyToolClosed() async {
        for tool in ToolCatalog.all() {
            let result = await call(tools(), tool.name, ["not_an_argument": true])
            #expect(result.isError && result.text.contains("Not an argument"), "\(tool.name)")
        }
    }

    @Test("A wrong type is refused, not coerced")
    func wrongTypes() async {
        let rate = await call(tools(), ToolCatalog.speakName, ["text": "a", "rate": "fast"])
        #expect(rate.isError && rate.text.contains("a number was expected"))
        let flag = await call(
            tools(), ToolCatalog.speakName,
            ["text": "a", "prefers_assistive_technology_settings": "yes"])
        #expect(flag.isError && flag.text.contains("true or false was expected"))
        let text = await call(tools(), ToolCatalog.speakName, ["text": 5])
        #expect(text.isError && text.text.contains("text was expected"))
        let limit = await call(tools(), ToolCatalog.listVoicesName, ["limit": 1.5])
        #expect(limit.isError && limit.text.contains("a whole number was expected"))
    }

    @Test("A refusal by the sandbox names the tool that lets the person choose the folder, and one by the folder's mode does not")
    func refusals() {
        #expect(ToolError.macOSRefused(path: "/etc/a.wav").message.contains("speech_synthesis_choose_folder"))
        let folders = ChosenFolders(paths: ["/Users/user/Work"], canWrite: true)
        let outside = ToolError.macOSRefusal(path: "/etc/a.wav", folders: folders)
        #expect(outside.contains("outside the folders the person chose"))
        #expect(outside.contains("/Users/user/Work"))
        #expect(outside.contains("speech_synthesis_choose_folder"))
        let inside = ToolError.macOSRefusal(path: "/Users/user/Work/a.wav", folders: folders)
        #expect(inside.contains("Files & Folders"))
        #expect(!inside.contains("speech_synthesis_choose_folder"))
        #expect(ToolError.filePermissionRefused(path: "/p").message.contains("not a sandbox or privacy refusal"))
    }
}
