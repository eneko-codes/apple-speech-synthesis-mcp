import AVFAudio
import Foundation

public enum ToolCatalog {

    public static let statusName = "speech_synthesis_status"
    public static let listVoicesName = "speech_synthesis_list_voices"
    public static let speakName = "speech_synthesis_speak"
    public static let pauseName = "speech_synthesis_pause"
    public static let continueName = "speech_synthesis_continue"
    public static let stopName = "speech_synthesis_stop"
    public static let writeName = "speech_synthesis_write"
    public static let requestPersonalVoiceAuthorizationName =
        "speech_synthesis_request_personal_voice_authorization"

    public static let offsetRange = 0...10_000_000

    public static let voiceLimitRange = 1...100
    public static let defaultVoiceLimit = 40
    public static let markerLimitRange = 1...200
    public static let defaultMarkerLimit = 50

    public static let longestText = 20_000
    public static let pronunciationCountRange = 1...200
    public static let pronunciationLocationRange = 0...longestText
    public static let pronunciationLengthRange = 1...longestText
    public static let pronunciationWidth = 200

    public static let rateRange =
        Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate)
    public static let defaultRate = Double(AVSpeechUtteranceDefaultSpeechRate)
    public static let pitchRange = 0.5...2.0
    public static let defaultPitch = 1.0
    public static let volumeRange = 0.0...1.0
    public static let defaultVolume = 1.0
    public static let delayRange = 0.0...60.0

    public static let audioFileExtensions = ["wav", "caf", "aiff", "aif", "aifc", "au", "w64"]

    public static let callTimeout = Duration.seconds(150)

    static func argumentNames(of name: String) -> [String] {
        guard let tool = all().first(where: { $0.name == name }),
            case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"]
        else { return [] }
        return properties.keys.sorted()
    }

    public static func all() -> [Tool] {
        [status, listVoices, speak, pause, continueSpeaking, stop, write, requestAuthorization]
    }

    private static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        schema["additionalProperties"] = .bool(false)
        return .object(schema)
    }

    private static func string(_ description: String) -> Value {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolean(_ description: String, default defaultValue: Bool) -> Value {
        .object([
            "type": .string("boolean"), "description": .string(description), "default": .bool(defaultValue),
        ])
    }

    private static func integer(
        _ description: String, minimum: Int, maximum: Int, default defaultValue: Int
    ) -> Value {
        .object([
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(minimum), "maximum": .int(maximum), "default": .int(defaultValue),
        ])
    }

    private static func integer(_ description: String, minimum: Int, maximum: Int) -> Value {
        .object([
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(minimum), "maximum": .int(maximum),
        ])
    }

    private static func number(
        _ description: String, range: ClosedRange<Double>, default defaultValue: Double
    ) -> Value {
        .object([
            "type": .string("number"),
            "description": .string(
                "\(description) From \(range.lowerBound) to \(range.upperBound); a value outside that is moved to the nearest end and reported. Default \(defaultValue)."
            ),
            "minimum": .double(range.lowerBound), "maximum": .double(range.upperBound),
            "default": .double(defaultValue),
        ])
    }

    private static func stringEnum(_ description: String, values: [String]) -> Value {
        .object([
            "type": .string("string"), "description": .string(description),
            "enum": .array(values.map { .string($0) }),
        ])
    }

    private static func array(_ description: String, items: Value, count: ClosedRange<Int>)
        -> Value
    {
        .object([
            "type": .string("array"), "description": .string(description), "items": items,
            "minItems": .int(count.lowerBound), "maxItems": .int(count.upperBound),
        ])
    }

    private static func limitProperty(
        _ things: String, range: ClosedRange<Int>, default fallback: Int, order: String
    ) -> Value {
        integer(
            "How many \(things) to return, \(range.lowerBound)–\(range.upperBound). Ordered \(order).",
            minimum: range.lowerBound, maximum: range.upperBound, default: fallback)
    }

    private static func offsetProperty(_ things: String) -> Value {
        integer(
            "How many \(things) to skip, to reach the next page of them.",
            minimum: offsetRange.lowerBound, maximum: offsetRange.upperBound, default: 0)
    }

    private static let boundaryHelp = """
        Where the change takes effect: immediate, or word to finish the word being spoken first. \
        Default immediate.
        """

    private static let outputPathHelp = """
        Absolute path, or one starting with ~, of the new audio file, inside ~/Downloads: macOS \
        refuses a file anywhere else. ~ is expanded, .. removed and symlinks followed. Nothing may \
        exist at it already, and its folder must exist. The extension chooses the container: \
        \(audioFileExtensions.map { ".\($0)" }.joined(separator: ", ")).
        """

    private static var utteranceProperties: [String: Value] {
        [
            "text": string(
                """
                Plain text to speak, up to \(longestText) UTF-16 code units (about as many characters). Give exactly one of \
                text and ssml.
                """),
            "ssml": string(
                """
                An SSML document, up to \(longestText) UTF-16 code units, whose root is <speak>. \
                Give exactly one of text and ssml. rate and pitch_multiplier do not apply to \
                SSML; a <voice> element picks voices inside the document.
                """),
            "voice_identifier": string(
                """
                The identifier of a voice, as speech_synthesis_list_voices shows it. A voice \
                that is not downloaded on this Mac is refused. Omit both voice arguments for \
                the system's default voice. Give at most one of voice_identifier and voice_language.
                """),
            "voice_language": string(
                """
                A BCP 47 code such as en-US: AVSpeechSynthesisVoice picks the best voice it \
                has for it (enhanced quality when installed). Give at most one of \
                voice_identifier and voice_language.
                """),
            "rate": number(
                "How fast to speak; lower is slower.", range: rateRange, default: defaultRate),
            "pitch_multiplier": number(
                "The baseline pitch; 1 is unchanged.", range: pitchRange, default: defaultPitch),
            "volume": number(
                "The volume of this utterance, 0 silent to 1 loudest.", range: volumeRange,
                default: defaultVolume),
            "pre_utterance_delay": number(
                "Seconds of silence before the utterance.", range: delayRange, default: 0),
            "post_utterance_delay": number(
                "Seconds of silence after the utterance.", range: delayRange, default: 0),
            "prefers_assistive_technology_settings": boolean(
                """
                When true and an assistive technology such as VoiceOver is on, the user's own \
                voice, rate and other settings replace this utterance's.
                """, default: false),
            "pronunciations": array(
                """
                IPA pronunciations for parts of text (AVSpeechSynthesisIPANotationAttribute); \
                refused with ssml, which has its own phoneme element.
                """,
                items: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "location": integer(
                            "UTF-16 code units from the start of text to the first unit of the part.",
                            minimum: pronunciationLocationRange.lowerBound,
                            maximum: pronunciationLocationRange.upperBound),
                        "length": integer(
                            "UTF-16 code units in the part.",
                            minimum: pronunciationLengthRange.lowerBound,
                            maximum: pronunciationLengthRange.upperBound),
                        "ipa": string("International Phonetic Alphabet symbols to speak the part with, up to \(pronunciationWidth) characters."),
                    ]),
                    "required": .array([.string("location"), .string("length"), .string("ipa")]),
                    "additionalProperties": .bool(false),
                ]), count: pronunciationCountRange),
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Speech synthesis state and permissions",
        description: """
            Reads the state of the shared AVSpeechSynthesizer that speech_synthesis_speak uses, \
            the Personal Voice authorization (without asking for it), how many voices exist, \
            the locale's language code and the speech-rate limits. It opens no file, shows no \
            permission dialog, speaks and writes nothing.

            Returns the scope in one sentence, whether the synthesizer is speaking and whether it is \
            paused, the authorization (notDetermined, denied, unsupported or authorized) with where in \
            System Settings Personal Voice is allowed, the voice count, the current language code, the \
            lowest, highest and default rate, the file extensions write accepts, the longest text, \
            the folder it writes in, the path and process id of this server's binary, and where to allow \
            that folder when macOS refuses it.
            """,
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .read, on: "speech synthesizer"
    )

    static let listVoices = Tool(
        name: listVoicesName,
        title: "List speech voices",
        description: """
            Lists the voices AVSpeechSynthesisVoice.speechVoices() reports for this Mac, \
            filtered by the arguments given. A voice that is not downloaded is not listed. \
            Personal voices appear only when Personal Voice is authorized.

            Returns \(defaultVoiceLimit) voices to a page, ordered by language, then name, \
            then identifier. Each row holds the identifier, name and BCP 47 language, quality \
            (default, enhanced or premium), gender, traits (isNoveltyVoice, isPersonalVoice) \
            and the audio format the voice produces (sample rate, bit depth, float or integer).
            """,
        inputSchema: object(
            properties: [
                "language": string(
                    """
                    Keep voices whose language starts with this BCP 47 text, case-insensitive: \
                    en keeps every English voice, en-GB only British ones.
                    """),
                "quality": stringEnum(
                    "Keep voices of this quality.", values: VoiceQuality.allCases.map(\.rawValue)),
                "gender": stringEnum(
                    "Keep voices of this gender.", values: VoiceGender.allCases.map(\.rawValue)),
                "trait": stringEnum(
                    "Keep voices that have this trait.", values: VoiceTrait.allCases.map(\.rawValue)),
                "limit": limitProperty(
                    "voices", range: voiceLimitRange, default: defaultVoiceLimit,
                    order: "by language, name, identifier"),
                "offset": offsetProperty("voices"),
            ]),
        annotations: .init(
            readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .read, on: "voice"
    )

    static let speak = Tool(
        name: speakName,
        title: "Speak text aloud",
        description: """
            Adds one utterance to the queue of the shared AVSpeechSynthesizer, which speaks it \
            through this Mac's speakers now, or after the utterances already queued. The call \
            returns when the utterance is queued, not when it has been spoken. Speaking cannot be \
            taken back. Writes no file.

            Returns the length of the utterance in UTF-16 code units, the voice it will be spoken \
            with (name, language and identifier when voice_identifier was given, otherwise the \
            language asked for or the system's default voice), whether the synthesizer is speaking and whether it \
            is paused after the utterance was queued, and a notice for each argument that was \
            moved or ignored.
            """,
        inputSchema: object(properties: utteranceProperties),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false
        ),
        effect: .create, on: "utterance"
    )

    static let pause = Tool(
        name: pauseName,
        title: "Pause speech",
        description: """
            Pauses the shared AVSpeechSynthesizer at the boundary given. With immediate, \
            speech resumes from the exact point; with word, from the word after the last one spoken.

            Returns whether the synthesizer reported success (it reports failure when nothing was \
            speaking), and whether it is speaking and paused afterwards.
            """,
        inputSchema: object(properties: [
            "boundary": stringEnum(boundaryHelp, values: SpeechBoundary.allCases.map(\.rawValue))
        ]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "speech synthesizer"
    )

    static let continueSpeaking = Tool(
        name: continueName,
        title: "Continue speech",
        description: """
            Resumes the shared AVSpeechSynthesizer from the point where it was paused. It has \
            an effect only while the synthesizer is paused.

            Returns whether the synthesizer reported success (it reports failure when it was not \
            paused), and whether it is speaking and paused afterwards.
            """,
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "speech synthesizer"
    )

    static let stop = Tool(
        name: stopName,
        title: "Stop speech",
        description: """
            Stops the shared AVSpeechSynthesizer at the boundary given, cancels the utterance \
            being spoken and removes every utterance still waiting in the queue. The removed \
            utterances are not kept: their text has to be queued again with speech_synthesis_speak.

            Returns whether the synthesizer reported success (it reports failure when nothing was \
            speaking, as when the speech had already ended), and whether it is speaking and paused afterwards.
            """,
        inputSchema: object(properties: [
            "boundary": stringEnum(boundaryHelp, values: SpeechBoundary.allCases.map(\.rawValue))
        ]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "speech synthesizer",
        unconfirmedBecause: "Stopping speech is the purpose of the call, and the removed utterances are text the caller still has and can queue again."
    )

    static let write = Tool(
        name: writeName,
        title: "Write synthesized speech to a file",
        description: """
            Synthesizes the text with a synthesizer of its own, silently, and writes the audio \
            the voice produces, in that voice's own linear PCM format, to a new file. It plays \
            nothing and does not touch the shared synthesizer. The file is created at \
            output_path and nothing else is changed; a call that fails removes the partial file \
            it made. A call that passes the time limit cannot be stopped and may still write.

            Returns the file name, the path, the length of the text in UTF-16 code units, the voice \
            (name, language and identifier when voice_identifier was given, otherwise the language \
            asked for or the system's default voice), the duration in seconds, the frame count, the sample rate, the \
            channel count and the size in bytes of the file, read back after it was closed. With \
            include_markers, also the markers the synthesizer produced (word, sentence, \
            paragraph, phoneme, bookmark) in order, each with its byte offset into the audio and \
            its range in the utterance text in UTF-16 code units.
            """,
        inputSchema: object(
            properties: utteranceProperties.merging([
                "output_path": string(outputPathHelp),
                "include_markers": boolean(
                    "Also return the markers the synthesizer reports with the audio.",
                    default: false),
                "limit": limitProperty(
                    "markers", range: markerLimitRange, default: defaultMarkerLimit,
                    order: "by position in the audio"),
                "offset": offsetProperty("markers"),
            ]) { first, _ in first },
            required: ["output_path"]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false
        ),
        effect: .create, on: "audio file"
    )

    static let requestAuthorization = Tool(
        name: requestPersonalVoiceAuthorizationName,
        title: "Request Personal Voice access",
        description: """
            Asks macOS to let this server use the user's Personal Voices. When the \
            authorization is not yet determined, macOS shows its own dialog and waits for the \
            person at the keyboard; the answer is saved and is not asked again. Changes no \
            setting by itself.

            Returns the authorization after the request: notDetermined, denied, unsupported or \
            authorized.
            """,
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "personal voice authorization"
    )
}
