import AVFAudio
import Foundation

public enum ToolCatalog {

    static let prefix = "speech_synthesis"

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
        [
            ChosenFolders.tool(prefix: prefix),
            status, listVoices, speak, pause, continueSpeaking, stop, write, requestAuthorization,
        ]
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

    private static func string(_ description: String, maxLength: Int) -> Value {
        .object([
            "type": .string("string"), "description": .string(description),
            "maxLength": .int(maxLength),
        ])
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
            "description": .string(description),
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
            "\(things.prefix(1).uppercased())\(things.dropFirst()) to return.",
            minimum: range.lowerBound, maximum: range.upperBound, default: fallback)
    }

    private static func offsetProperty(_ things: String) -> Value {
        integer(
            "\(things.prefix(1).uppercased())\(things.dropFirst()) to skip.",
            minimum: offsetRange.lowerBound, maximum: offsetRange.upperBound, default: 0)
    }

    private static let boundaryHelp = "Where the change takes effect."

    private static let outputPathHelp = "Absolute path of the new audio file; its extension chooses the container."

    private static var utteranceProperties: [String: Value] {
        [
            "text": string("Plain text to speak, instead of ssml.", maxLength: longestText),
            "ssml": string("SSML document to speak, instead of text.", maxLength: longestText),
            "voice_identifier": string("Identifier of the voice to speak with."),
            "voice_language": string("BCP 47 language code; the best voice for it is used."),
            "rate": number("Speaking rate.", range: rateRange, default: defaultRate),
            "pitch_multiplier": number("Baseline pitch.", range: pitchRange, default: defaultPitch),
            "volume": number("Volume of this utterance.", range: volumeRange, default: defaultVolume),
            "pre_utterance_delay": number(
                "Seconds of silence before the utterance.", range: delayRange, default: 0),
            "post_utterance_delay": number(
                "Seconds of silence after the utterance.", range: delayRange, default: 0),
            "prefers_assistive_technology_settings": boolean(
                "Use the user's assistive technology voice settings when they are on.", default: false),
            "pronunciations": array(
                "IPA pronunciations for parts of the text.",
                items: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "location": integer(
                            "UTF-16 offset of the first unit of the part.",
                            minimum: pronunciationLocationRange.lowerBound,
                            maximum: pronunciationLocationRange.upperBound),
                        "length": integer(
                            "UTF-16 units in the part.",
                            minimum: pronunciationLengthRange.lowerBound,
                            maximum: pronunciationLengthRange.upperBound),
                        "ipa": .object([
                            "type": .string("string"),
                            "description": .string("IPA symbols to speak the part with."),
                            "maxLength": .int(pronunciationWidth),
                        ]),
                    ]),
                    "required": .array([.string("location"), .string("length"), .string("ipa")]),
                    "additionalProperties": .bool(false),
                ]), count: pronunciationCountRange),
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Speech synthesis state and permissions",
        description: "Reports the speech synthesizer state, Personal Voice authorization, voice count, speech-rate limits and chosen folders.",
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .read, on: "speech synthesizer"
    )

    static let listVoices = Tool(
        name: listVoicesName,
        title: "List speech voices",
        description: "Lists the speech voices installed on this Mac, filtered by language, quality, gender or trait.",
        inputSchema: object(
            properties: [
                "language": string("Keep voices whose BCP 47 language starts with this text."),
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
        description: "Queues text or SSML to be spoken aloud through this Mac's speakers.",
        inputSchema: object(properties: utteranceProperties),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false
        ),
        effect: .create, on: "utterance"
    )

    static let pause = Tool(
        name: pauseName,
        title: "Pause speech",
        description: "Pauses the speech being spoken.",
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
        description: "Resumes speech that was paused.",
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "speech synthesizer"
    )

    static let stop = Tool(
        name: stopName,
        title: "Stop speech",
        description: "Stops the speech being spoken and empties the queue of utterances.",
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
        description: "Synthesizes text or SSML silently into a new audio file in a chosen folder.",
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
        description: "Asks macOS to let this server use the user's Personal Voices.",
        inputSchema: object(properties: [:]),
        annotations: .init(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "personal voice authorization"
    )
}
