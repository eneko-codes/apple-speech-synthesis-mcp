import Foundation

public struct CanonicalPath: Sendable, Equatable {
    public let path: String

    public init(path: String) {
        self.path = path
    }
}

public enum DestinationState: Sendable, Equatable {
    case free
    case exists
    case parentMissing
}

public enum SpeechBoundary: String, Sendable, Equatable, CaseIterable {
    case immediate
    case word
}

public enum VoiceQuality: String, Sendable, Equatable, CaseIterable {
    case `default`
    case enhanced
    case premium
}

public enum VoiceGender: String, Sendable, Equatable, CaseIterable {
    case unspecified
    case male
    case female
}

public enum VoiceTrait: String, Sendable, Equatable, CaseIterable {
    case isNoveltyVoice
    case isPersonalVoice
}

public enum PersonalVoiceAuthorization: String, Sendable, Equatable {
    case notDetermined
    case denied
    case unsupported
    case authorized
}

public struct VoiceInfo: Sendable, Equatable {
    public let identifier: String
    public let name: String
    public let language: String
    public let quality: VoiceQuality
    public let gender: VoiceGender
    public let traits: [VoiceTrait]
    public let sampleRate: Int?
    public let bitDepth: Int?
    public let isFloat: Bool?

    public init(
        identifier: String, name: String, language: String, quality: VoiceQuality,
        gender: VoiceGender, traits: [VoiceTrait], sampleRate: Int?, bitDepth: Int?, isFloat: Bool?
    ) {
        self.identifier = identifier
        self.name = name
        self.language = language
        self.quality = quality
        self.gender = gender
        self.traits = traits
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.isFloat = isFloat
    }
}

public struct Pronunciation: Sendable, Equatable {
    public let location: Int
    public let length: Int
    public let ipa: String

    public init(location: Int, length: Int, ipa: String) {
        self.location = location
        self.length = length
        self.ipa = ipa
    }
}

public enum UtteranceText: Sendable, Equatable {
    case plain(String, pronunciations: [Pronunciation])
    case ssml(String)

    public var length: Int {
        switch self {
        case .plain(let text, _), .ssml(let text): return text.utf16.count
        }
    }
}

public struct VoiceSelection: Sendable, Equatable {
    public let identifier: String?
    public let language: String?

    public init(identifier: String? = nil, language: String? = nil) {
        self.identifier = identifier
        self.language = language
    }
}

public struct UtteranceRequest: Sendable, Equatable {
    public var text: UtteranceText
    public var voice: VoiceSelection
    public var rate: Double?
    public var pitchMultiplier: Double?
    public var volume: Double?
    public var preUtteranceDelay: Double?
    public var postUtteranceDelay: Double?
    public var prefersAssistiveTechnologySettings: Bool?

    public init(
        text: UtteranceText, voice: VoiceSelection = VoiceSelection(), rate: Double? = nil,
        pitchMultiplier: Double? = nil, volume: Double? = nil, preUtteranceDelay: Double? = nil,
        postUtteranceDelay: Double? = nil, prefersAssistiveTechnologySettings: Bool? = nil
    ) {
        self.text = text
        self.voice = voice
        self.rate = rate
        self.pitchMultiplier = pitchMultiplier
        self.volume = volume
        self.preUtteranceDelay = preUtteranceDelay
        self.postUtteranceDelay = postUtteranceDelay
        self.prefersAssistiveTechnologySettings = prefersAssistiveTechnologySettings
    }
}

public struct SynthesizerState: Sendable, Equatable {
    public let isSpeaking: Bool
    public let isPaused: Bool

    public init(isSpeaking: Bool, isPaused: Bool) {
        self.isSpeaking = isSpeaking
        self.isPaused = isPaused
    }
}

public struct ControlOutcome: Sendable, Equatable {
    public let succeeded: Bool
    public let state: SynthesizerState

    public init(succeeded: Bool, state: SynthesizerState) {
        self.succeeded = succeeded
        self.state = state
    }
}

public struct SpeechMarker: Sendable, Equatable {
    public let kind: String
    public let byteSampleOffset: Int
    public let location: Int
    public let length: Int
    public let bookmarkName: String
    public let phoneme: String

    public init(
        kind: String, byteSampleOffset: Int, location: Int, length: Int, bookmarkName: String,
        phoneme: String
    ) {
        self.kind = kind
        self.byteSampleOffset = byteSampleOffset
        self.location = location
        self.length = length
        self.bookmarkName = bookmarkName
        self.phoneme = phoneme
    }
}

public struct MarkerWindow: Sendable, Equatable {
    public let offset: Int
    public let limit: Int

    public init(offset: Int, limit: Int) {
        self.offset = offset
        self.limit = limit
    }
}

public struct WriteReceipt: Sendable, Equatable {
    public let path: String
    public let frames: Int
    public let sampleRate: Double
    public let channels: Int
    public let bytes: Int
    public let markerTotal: Int
    public let markers: [SpeechMarker]

    public init(
        path: String, frames: Int, sampleRate: Double, channels: Int, bytes: Int,
        markerTotal: Int, markers: [SpeechMarker]
    ) {
        self.path = path
        self.frames = frames
        self.sampleRate = sampleRate
        self.channels = channels
        self.bytes = bytes
        self.markerTotal = markerTotal
        self.markers = markers
    }

    public var durationSeconds: Double { sampleRate > 0 ? Double(frames) / sampleRate : 0 }
}

public struct RateBounds: Sendable, Equatable {
    public let minimum: Double
    public let maximum: Double
    public let standard: Double

    public init(minimum: Double, maximum: Double, standard: Double) {
        self.minimum = minimum
        self.maximum = maximum
        self.standard = standard
    }
}
