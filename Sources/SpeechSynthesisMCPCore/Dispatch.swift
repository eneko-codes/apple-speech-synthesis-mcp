import Foundation

public struct SpeechSynthesisTools: ToolHandler {
    private let store: any SpeechStore
    private let scope: PathScope
    private let format: Format
    private let timeout: Duration

    struct Reply {
        let text: String
        let objects: [TouchedObject]

        init(_ text: String, objects: [TouchedObject]) {
            self.text = text
            self.objects = objects
        }
    }

    public init(store: any SpeechStore, timeout: Duration = ToolCatalog.callTimeout) {
        self.store = store
        self.format = Format()
        self.scope = PathScope(store: store)
        self.timeout = timeout
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let declared = declaredObjects(in: parameters.arguments)
        let trail = FinderAlias.Trail()
        let outcome = await FinderAlias.$trail.withValue(trail) {
            await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                await Deadline.run(within: timeout) {
                    do {
                        return Result<Reply, any Error>.success(try await run(parameters))
                    } catch {
                        return .failure(error)
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(text: ToolStandard.withNotices(trail.notices, reply.text), objects: reply.objects)
        case .failure(let error)?:
            return failure(error, tool: parameters.name, since: started, objects: declared, notices: trail.notices)
        case nil:
            return failure(
                ToolError.timedOut(
                    seconds: Int(timeout.components.seconds), kind: Self.timeoutKind(parameters.name)),
                tool: parameters.name, since: started, objects: declared, notices: trail.notices)
        }
    }

    func declaredObjects(in arguments: [String: Value]?) -> [TouchedObject] {
        var found: [TouchedObject] = []
        if let text = arguments?["output_path"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        {
            let path = URL(fileURLWithPath: UserHome.expandingTilde(in: text)).standardizedFileURL.path
            found.append(TouchedObject(name: URL(fileURLWithPath: path).lastPathComponent, identifier: path))
        }
        if let identifier = arguments?["voice_identifier"]?.stringValue {
            found.append(voiceObject(identifier: ToolStandard.echo(identifier)))
        }
        return found
    }

    func voiceObject(identifier: String) -> TouchedObject {
        guard let voice = store.voices().first(where: { $0.identifier == identifier }) else {
            return TouchedObject(name: identifier, identifier: identifier)
        }
        return Self.object(of: voice)
    }

    static func object(of voice: VoiceInfo) -> TouchedObject {
        TouchedObject(name: Format.voiceLabel(voice), identifier: voice.identifier)
    }

    static func timeoutKind(_ tool: String) -> ToolError.TimeoutKind {
        switch tool {
        case ToolCatalog.speakName: return .speaks
        case ToolCatalog.writeName: return .writesFile
        case ToolCatalog.requestPersonalVoiceAuthorizationName: return .asksPermission
        case ToolCatalog.pauseName, ToolCatalog.continueName, ToolCatalog.stopName: return .controls
        default: return .reads
        }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant,
        objects: [TouchedObject], notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        let reported =
            error as? ToolError
            ?? ToolError.systemFailure(domain: (error as NSError).domain, code: (error as NSError).code)
        return ToolOutput(
            failure: Diagnostics.kind(of: reported), text: ToolStandard.withNotices(notices, reported.message),
            objects: objects)
    }

    private func run(_ parameters: ToolCall) async throws -> Reply {
        guard ToolCatalog.all().contains(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let arguments = Arguments(parameters.arguments)
        try arguments.requireOnly(ToolCatalog.argumentNames(of: parameters.name))

        switch parameters.name {
        case ToolCatalog.statusName:
            return await status()
        case ToolCatalog.listVoicesName:
            return try listVoices(arguments)
        case ToolCatalog.speakName:
            return try await speak(arguments)
        case ToolCatalog.pauseName:
            let outcome = await store.pauseSpeaking(at: try boundary(arguments))
            return Reply(format.control("pause", outcome), objects: [Self.synthesizer])
        case ToolCatalog.continueName:
            return Reply(format.control("continue", await store.continueSpeaking()), objects: [Self.synthesizer])
        case ToolCatalog.stopName:
            let outcome = await store.stopSpeaking(at: try boundary(arguments))
            return Reply(format.control("stop", outcome), objects: [Self.synthesizer])
        case ToolCatalog.writeName:
            return try await write(arguments)
        case ToolCatalog.requestPersonalVoiceAuthorizationName:
            return Reply(
                format.authorization(await store.requestPersonalVoiceAuthorization()),
                objects: [TouchedObject(name: "Personal Voice authorization")])
        default:
            throw ToolError.unknownTool(parameters.name)
        }
    }

    static let synthesizer = TouchedObject(name: "shared speech synthesizer")

    private func status() async -> Reply {
        Reply(format.status(
            Format.StatusReport(
                state: await store.state(),
                authorization: store.personalVoiceAuthorizationStatus(),
                voiceCount: store.voices().count, languageCode: store.currentLanguageCode(),
                rates: store.rateBounds(), binaryPath: Self.binaryPath)),
            objects: [])
    }

    private func listVoices(_ arguments: Arguments) throws -> Reply {
        let language = try arguments.optionalString("language")?.lowercased()
        let quality = try enumeration("quality", VoiceQuality.self, arguments)
        let gender = try enumeration("gender", VoiceGender.self, arguments)
        let trait = try enumeration("trait", VoiceTrait.self, arguments)
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultVoiceLimit, limits: ToolCatalog.voiceLimitRange)
        let rows = store.voices().filter { voice in
            (language.map { voice.language.lowercased().hasPrefix($0) } ?? true)
                && (quality.map { voice.quality == $0 } ?? true)
                && (gender.map { voice.gender == $0 } ?? true)
                && (trait.map { voice.traits.contains($0) } ?? true)
        }.sorted {
            ($0.language, $0.name, $0.identifier) < ($1.language, $1.name, $1.identifier)
        }
        return Reply(
            format.voices(rows, limit: page.limit, offset: page.offset, notices: arguments.notices),
            objects: rows.dropFirst(page.offset).prefix(page.limit).map(Self.object(of:)))
    }

    private func speak(_ arguments: Arguments) async throws -> Reply {
        let request = try utterance(arguments)
        let state = try await store.speak(request)
        let voice = voiceDescription(request.voice)
        let characters = request.text.length
        return Reply(
            format.speak(state, characters: characters, voice: voice.label, notices: arguments.notices),
            objects: [TouchedObject(name: "utterance of \(characters) UTF-16 code units")]
                + voice.objects)
    }

    private func voiceDescription(_ selection: VoiceSelection) -> (label: String, objects: [TouchedObject]) {
        if let identifier = selection.identifier, let voice = store.voices().first(where: { $0.identifier == identifier }) {
            return ("the voice \(Format.voiceLabel(voice)) (\(voice.identifier))", [Self.object(of: voice)])
        }
        if let language = selection.language {
            return ("the best voice for \(ToolStandard.echo(language))", [])
        }
        return ("the system's default voice", [])
    }

    private func write(_ arguments: Arguments) async throws -> Reply {
        let output = try scope.resolveForWrite(try arguments.requiredString("output_path"))
        let fileExtension = (output.path as NSString).pathExtension.lowercased()
        guard ToolCatalog.audioFileExtensions.contains(fileExtension) else {
            throw ToolError.unsupportedExtension(
                given: fileExtension, allowed: ToolCatalog.audioFileExtensions)
        }
        let includeMarkers = try arguments.bool("include_markers", default: false)
        if !includeMarkers {
            for name in ["limit", "offset"] where arguments.isGiven(name) {
                throw ToolError.badArgument(name: name, reason: "it pages markers: pass include_markers=true")
            }
        }
        let window: MarkerWindow? =
            includeMarkers
            ? try {
                let page = try arguments.page(
                    defaultLimit: ToolCatalog.defaultMarkerLimit, limits: ToolCatalog.markerLimitRange)
                return MarkerWindow(offset: page.offset, limit: page.limit)
            }() : nil
        let request = try utterance(arguments)
        switch store.destinationState(output) {
        case .exists: throw ToolError.outputExists(path: output.path)
        case .parentMissing: throw ToolError.outputFolderMissing(path: output.path)
        case .free: break
        }
        let receipt = try await store.write(request, to: output, markers: window)
        return Reply(
            format.written(
                receipt, window: window, notices: arguments.notices,
                characters: request.text.length, voice: voiceDescription(request.voice).label),
            objects: [
                TouchedObject(name: (receipt.path as NSString).lastPathComponent, identifier: receipt.path)
            ] + voiceDescription(request.voice).objects)
    }

    private func boundary(_ arguments: Arguments) throws -> SpeechBoundary {
        try enumeration("boundary", SpeechBoundary.self, arguments) ?? .immediate
    }

    private func enumeration<Case: RawRepresentable & CaseIterable>(
        _ name: String, _ type: Case.Type, _ arguments: Arguments
    ) throws -> Case? where Case.RawValue == String {
        guard let raw = try arguments.optionalString(name) else { return nil }
        guard let value = Case(rawValue: raw) else {
            let allowed = Case.allCases.map(\.rawValue).joined(separator: ", ")
            throw ToolError.badArgument(name: name, reason: "one of \(allowed) was expected")
        }
        return value
    }

    private func utterance(_ arguments: Arguments) throws -> UtteranceRequest {
        let plain = try arguments.optionalText("text")
        let ssml = try arguments.optionalText("ssml")
        let identifier = try arguments.optionalString("voice_identifier")
        let language = try arguments.optionalString("voice_language")
        if identifier != nil && language != nil {
            throw ToolError.badArgument(
                name: "voice_language", reason: "give voice_identifier or voice_language, not both")
        }
        var rate = try arguments.optionalQuantity("rate", in: ToolCatalog.rateRange)
        var pitch = try arguments.optionalQuantity("pitch_multiplier", in: ToolCatalog.pitchRange)
        let volume = try arguments.optionalQuantity("volume", in: ToolCatalog.volumeRange)
        let preDelay = try arguments.optionalQuantity("pre_utterance_delay", in: ToolCatalog.delayRange)
        let postDelay = try arguments.optionalQuantity("post_utterance_delay", in: ToolCatalog.delayRange)
        let assistive = arguments.isGiven("prefers_assistive_technology_settings")
            ? try arguments.bool("prefers_assistive_technology_settings") : nil
        let pronunciations = try pronunciationList(arguments)

        let text: UtteranceText
        switch (plain, ssml) {
        case (let plain?, nil):
            try Self.checkLength(plain, name: "text")
            try Self.checkPronunciations(pronunciations, in: plain)
            text = .plain(plain, pronunciations: pronunciations)
        case (nil, let ssml?):
            try Self.checkLength(ssml, name: "ssml")
            guard pronunciations.isEmpty else {
                throw ToolError.badArgument(
                    name: "pronunciations", reason: "they apply to text; ssml has its own phoneme element")
            }
            for (name, given) in [("rate", rate), ("pitch_multiplier", pitch)] where given != nil {
                arguments.noteIgnored("\(name) does not apply to ssml and was ignored.")
            }
            rate = nil
            pitch = nil
            text = .ssml(ssml)
        case (nil, nil):
            throw ToolError.badArgument(name: "text", reason: "give text or ssml")
        case (.some, .some):
            throw ToolError.badArgument(name: "ssml", reason: "give text or ssml, not both")
        }
        return UtteranceRequest(
            text: text, voice: VoiceSelection(identifier: identifier, language: language),
            rate: rate, pitchMultiplier: pitch, volume: volume, preUtteranceDelay: preDelay,
            postUtteranceDelay: postDelay, prefersAssistiveTechnologySettings: assistive)
    }

    private static func checkLength(_ text: String, name: String) throws {
        guard text.utf16.count <= ToolCatalog.longestText else {
            throw ToolError.badArgument(
                name: name,
                reason:
                    "it holds \(text.utf16.count) UTF-16 code units; the most is \(ToolCatalog.longestText). Speak it in several calls."
            )
        }
    }

    private func pronunciationList(_ arguments: Arguments) throws -> [Pronunciation] {
        guard let items = try arguments.optionalArray("pronunciations") else { return [] }
        guard ToolCatalog.pronunciationCountRange.contains(items.count) else {
            throw ToolError.badArgument(
                name: "pronunciations",
                reason:
                    "\(items.count) entries; from \(ToolCatalog.pronunciationCountRange.lowerBound) to \(ToolCatalog.pronunciationCountRange.upperBound) were expected"
            )
        }
        return try items.enumerated().map { index, item in
            guard case .object(let fields) = item else {
                throw ToolError.badArgument(
                    name: "pronunciations", reason: "entry \(index) must be an object")
            }
            try Arguments.requireOnly(
                fields, in: "pronunciations entry \(index)", allowed: ["ipa", "length", "location"])
            let entry = Arguments(fields)
            let ipa = try entry.requiredString("ipa")
            guard ipa.count <= ToolCatalog.pronunciationWidth else {
                throw ToolError.badArgument(
                    name: "ipa",
                    reason: "entry \(index) holds \(ipa.count) characters; the most is \(ToolCatalog.pronunciationWidth)"
                )
            }
            return Pronunciation(
                location: try entry.requiredIdentifier(
                    "location", in: ToolCatalog.pronunciationLocationRange),
                length: try entry.requiredIdentifier(
                    "length", in: ToolCatalog.pronunciationLengthRange),
                ipa: ipa)
        }
    }

    static func checkPronunciations(_ pronunciations: [Pronunciation], in text: String) throws {
        let units = text.utf16.count
        for (index, pronunciation) in pronunciations.enumerated()
        where pronunciation.location + pronunciation.length > units {
            throw ToolError.badArgument(
                name: "pronunciations",
                reason:
                    "entry \(index) ends at \(pronunciation.location + pronunciation.length), past the \(units) UTF-16 code units of text"
            )
        }
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            ?? "(unknown)"
    }
}
