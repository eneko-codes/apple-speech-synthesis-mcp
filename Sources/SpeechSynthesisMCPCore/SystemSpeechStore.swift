import AVFAudio
import Foundation

@MainActor
final class SpeechEngine {
    private var shared: AVSpeechSynthesizer?

    nonisolated init() {}

    private func synthesizer() -> AVSpeechSynthesizer {
        if let shared { return shared }
        let created = AVSpeechSynthesizer()
        shared = created
        return created
    }

    func state() -> SynthesizerState {
        let current = synthesizer()
        return SynthesizerState(isSpeaking: current.isSpeaking, isPaused: current.isPaused)
    }

    func speak(_ request: UtteranceRequest) throws -> SynthesizerState {
        let utterance = try Self.utterance(for: request)
        synthesizer().speak(utterance)
        return state()
    }

    func pause(at boundary: SpeechBoundary) -> ControlOutcome {
        let succeeded = synthesizer().pauseSpeaking(at: Self.boundary(boundary))
        return ControlOutcome(succeeded: succeeded, state: state())
    }

    func continueSpeaking() -> ControlOutcome {
        let succeeded = synthesizer().continueSpeaking()
        return ControlOutcome(succeeded: succeeded, state: state())
    }

    func stop(at boundary: SpeechBoundary) -> ControlOutcome {
        let succeeded = synthesizer().stopSpeaking(at: Self.boundary(boundary))
        return ControlOutcome(succeeded: succeeded, state: state())
    }

    func start(_ job: WriteJob, _ request: UtteranceRequest) throws {
        let utterance = try Self.utterance(for: request)
        let writer = AVSpeechSynthesizer()
        writer.delegate = job
        job.retain(writer)
        if job.wantsMarkers {
            writer.write(
                utterance, toBufferCallback: { job.receive($0) },
                toMarkerCallback: { job.receive(markers: $0) })
        } else {
            writer.write(utterance) { job.receive($0) }
        }
    }

    private static func boundary(_ boundary: SpeechBoundary) -> AVSpeechBoundary {
        switch boundary {
        case .immediate: return .immediate
        case .word: return .word
        }
    }

    static func utterance(for request: UtteranceRequest) throws -> AVSpeechUtterance {
        let utterance: AVSpeechUtterance
        switch request.text {
        case .plain(let text, let pronunciations):
            if pronunciations.isEmpty {
                utterance = AVSpeechUtterance(string: text)
            } else {
                let attributed = NSMutableAttributedString(string: text)
                for pronunciation in pronunciations {
                    attributed.addAttribute(
                        NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute),
                        value: pronunciation.ipa,
                        range: NSRange(location: pronunciation.location, length: pronunciation.length))
                }
                utterance = AVSpeechUtterance(attributedString: attributed)
            }
        case .ssml(let document):
            guard let parsed = AVSpeechUtterance(ssmlRepresentation: document) else {
                throw ToolError.invalidSSML
            }
            utterance = parsed
        }
        if let identifier = request.voice.identifier {
            guard let voice = AVSpeechSynthesisVoice(identifier: identifier) else {
                throw ToolError.voiceNotAvailable(identifier: identifier)
            }
            utterance.voice = voice
        } else if let language = request.voice.language {
            guard let voice = AVSpeechSynthesisVoice(language: language) else {
                throw ToolError.languageNotAvailable(code: language)
            }
            utterance.voice = voice
        }
        if let rate = request.rate { utterance.rate = Float(rate) }
        if let pitch = request.pitchMultiplier { utterance.pitchMultiplier = Float(pitch) }
        if let volume = request.volume { utterance.volume = Float(volume) }
        if let delay = request.preUtteranceDelay { utterance.preUtteranceDelay = delay }
        if let delay = request.postUtteranceDelay { utterance.postUtteranceDelay = delay }
        if let prefers = request.prefersAssistiveTechnologySettings {
            utterance.prefersAssistiveTechnologySettings = prefers
        }
        return utterance
    }
}

final class WriteJob: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let url: URL
    private let window: MarkerWindow?
    private var synthesizer: AVSpeechSynthesizer?
    private var file: AVAudioFile?
    private var created = false
    private var firstFormat: AVAudioFormat?
    private var frames = 0
    private var failure: ToolError?
    private var markerTotal = 0
    private var markers: [SpeechMarker] = []
    private var finished = false
    private var closed = false
    private var abandoned = false
    private var waiter: CheckedContinuation<Void, Never>?

    init(url: URL, window: MarkerWindow?, claimed: Bool = false) {
        self.url = url
        self.window = window
        self.created = claimed
        self.fileClaimed = claimed
    }

    private let fileClaimed: Bool

    static func refusal(creating code: Int32, path: String) -> ToolError {
        switch code {
        case EEXIST: return .outputExists(path: path)
        case EPERM: return .macOSRefused(path: path)
        case EACCES: return .filePermissionRefused(path: path)
        default: return .writeFailure("open failed with errno \(code)")
        }
    }

    static func claim(_ url: URL) throws {
        let descriptor = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
        guard descriptor >= 0 else { throw refusal(creating: errno, path: url.path) }
        close(descriptor)
    }

    var wantsMarkers: Bool { window != nil }

    func retain(_ synthesizer: AVSpeechSynthesizer) {
        lock.withLock { self.synthesizer = synthesizer }
    }

    func receive(_ buffer: AVAudioBuffer) {
        lock.withLock {
            guard failure == nil, !closed else { return }
            guard let pcm = buffer as? AVAudioPCMBuffer else {
                failure = .writeFailure("the synthesizer produced a buffer that is not linear PCM")
                return
            }
            guard pcm.frameLength > 0 else { return }
            do {
                if file == nil {
                    if !fileClaimed {
                        let descriptor = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
                        guard descriptor >= 0 else {
                            failure = Self.refusal(creating: errno, path: url.path)
                            return
                        }
                        close(descriptor)
                    }
                    created = true
                    file = try AVAudioFile(
                        forWriting: url, settings: pcm.format.settings,
                        commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                    firstFormat = pcm.format
                } else if pcm.format != firstFormat {
                    failure = .formatChanged(path: url.path)
                    return
                }
                try file?.write(from: pcm)
                frames += Int(pcm.frameLength)
            } catch {
                failure = Self.failure(for: error, path: url.path)
            }
        }
    }

    func receive(markers received: [AVSpeechSynthesisMarker]) {
        lock.withLock {
            guard let window, !closed else { return }
            for marker in received {
                if markerTotal >= window.offset && markers.count < window.limit {
                    markers.append(Self.marker(marker))
                }
                markerTotal += 1
            }
        }
    }

    private static func marker(_ marker: AVSpeechSynthesisMarker) -> SpeechMarker {
        let kind: String
        switch marker.mark {
        case .phoneme: kind = "phoneme"
        case .word: kind = "word"
        case .sentence: kind = "sentence"
        case .paragraph: kind = "paragraph"
        case .bookmark: kind = "bookmark"
        @unknown default: kind = "unknown"
        }
        return SpeechMarker(
            kind: kind, byteSampleOffset: Int(marker.byteSampleOffset),
            location: marker.textRange.location, length: marker.textRange.length,
            bookmarkName: marker.bookmarkName, phoneme: marker.phoneme)
    }

    private static func failure(for error: Error, path: String) -> ToolError {
        if let refusal = SystemSpeechStore.refusal(of: error, path: path) { return refusal }
        return .writeFailure("\((error as NSError).domain) \((error as NSError).code)")
    }

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        finish()
    }

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        finish()
    }

    private func finish() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            finished = true
            if abandoned {
                closed = true
                file = nil
                if created { try? FileManager.default.removeItem(at: url) }
            }
            defer { waiter = nil }
            return waiter
        }
        pending?.resume()
    }

    func abandon() {
        let removeNow = lock.withLock { () -> Bool in
            abandoned = true
            guard finished else { return false }
            closed = true
            file = nil
            return created
        }
        if removeNow { try? FileManager.default.removeItem(at: url) }
    }

    func whenFinished() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let alreadyFinished = lock.withLock { () -> Bool in
                if finished { return true }
                waiter = continuation
                return false
            }
            if alreadyFinished { continuation.resume() }
        }
    }

    func receipt() throws -> WriteReceipt {
        let snapshot = lock.withLock {
            closed = true
            file = nil
            return (failure, created, frames, markerTotal, markers, firstFormat)
        }
        let (failure, created, frames, markerTotal, markers, format) = snapshot
        func discard() {
            if created { try? FileManager.default.removeItem(at: url) }
        }
        if let failure {
            discard()
            throw failure
        }
        guard frames > 0, let format else {
            discard()
            throw ToolError.noAudioProduced
        }
        do {
            let reopened = try AVAudioFile(forReading: url)
            guard Int(reopened.length) == frames else {
                throw ToolError.writeFailure(
                    "the file holds \(reopened.length) frames and \(frames) were written")
            }
            let bytes =
                (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?
                .intValue ?? 0
            return WriteReceipt(
                path: url.path, frames: frames, sampleRate: format.sampleRate,
                channels: Int(format.channelCount), bytes: bytes,
                markerTotal: markerTotal, markers: markers)
        } catch {
            discard()
            throw (error as? ToolError) ?? Self.failure(for: error, path: url.path)
        }
    }
}

public struct SystemSpeechStore: SpeechStore {

    private let engine = SpeechEngine()

    public init() {}

    private var fileManager: FileManager { .default }

    public func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: "output_path",
                reason: "'\(ToolStandard.echo(path))' is not absolute. Give a full path, or one starting with ~")
        }
        let standardised = URL(fileURLWithPath: expanded).standardizedFileURL
        if fileManager.fileExists(atPath: standardised.path) {
            return CanonicalPath(path: standardised.resolvingSymlinksInPath().path)
        }
        var missing: [String] = []
        var ancestor = standardised
        while ancestor.path != "/" {
            missing.append(ancestor.lastPathComponent)
            ancestor = ancestor.deletingLastPathComponent()
            if fileManager.fileExists(atPath: ancestor.path) {
                let resolved = missing.reversed().reduce(ancestor.resolvingSymlinksInPath()) {
                    $0.appendingPathComponent($1)
                }
                return CanonicalPath(path: resolved.path)
            }
        }
        return CanonicalPath(path: standardised.path)
    }

    public func destinationState(_ path: WriteScopedPath) -> DestinationState {
        if (try? fileManager.attributesOfItem(atPath: path.path)) != nil { return .exists }
        var isDirectory: ObjCBool = false
        let parent = (path.path as NSString).deletingLastPathComponent
        guard fileManager.fileExists(atPath: parent, isDirectory: &isDirectory), isDirectory.boolValue
        else { return .parentMissing }
        return .free
    }

    public func voices() -> [VoiceInfo] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            let settings = voice.audioFileSettings
            let quality: VoiceQuality
            switch voice.quality {
            case .enhanced: quality = .enhanced
            case .premium: quality = .premium
            default: quality = .default
            }
            let gender: VoiceGender
            switch voice.gender {
            case .male: gender = .male
            case .female: gender = .female
            default: gender = .unspecified
            }
            var traits: [VoiceTrait] = []
            if voice.voiceTraits.contains(.isNoveltyVoice) { traits.append(.isNoveltyVoice) }
            if voice.voiceTraits.contains(.isPersonalVoice) { traits.append(.isPersonalVoice) }
            return VoiceInfo(
                identifier: voice.identifier, name: voice.name, language: voice.language,
                quality: quality, gender: gender, traits: traits,
                sampleRate: (settings[AVSampleRateKey] as? NSNumber)?.intValue,
                bitDepth: (settings[AVLinearPCMBitDepthKey] as? NSNumber)?.intValue,
                isFloat: (settings[AVLinearPCMIsFloatKey] as? NSNumber)?.boolValue)
        }
    }

    public func currentLanguageCode() -> String {
        AVSpeechSynthesisVoice.currentLanguageCode()
    }

    public func rateBounds() -> RateBounds {
        RateBounds(
            minimum: Double(AVSpeechUtteranceMinimumSpeechRate),
            maximum: Double(AVSpeechUtteranceMaximumSpeechRate),
            standard: Double(AVSpeechUtteranceDefaultSpeechRate))
    }

    public func personalVoiceAuthorizationStatus() -> PersonalVoiceAuthorization {
        Self.authorization(AVSpeechSynthesizer.personalVoiceAuthorizationStatus)
    }

    public func requestPersonalVoiceAuthorization() async -> PersonalVoiceAuthorization {
        Self.authorization(await AVSpeechSynthesizer.requestPersonalVoiceAuthorization())
    }

    private static func authorization(
        _ status: AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus
    ) -> PersonalVoiceAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .unsupported: return .unsupported
        case .authorized: return .authorized
        @unknown default: return .notDetermined
        }
    }

    public func state() async -> SynthesizerState {
        await engine.state()
    }

    public func speak(_ request: UtteranceRequest) async throws -> SynthesizerState {
        try await engine.speak(request)
    }

    public func pauseSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome {
        await engine.pause(at: boundary)
    }

    public func continueSpeaking() async -> ControlOutcome {
        await engine.continueSpeaking()
    }

    public func stopSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome {
        await engine.stop(at: boundary)
    }

    public func write(
        _ request: UtteranceRequest, to output: WriteScopedPath, markers: MarkerWindow?
    ) async throws -> WriteReceipt {
        let url = URL(fileURLWithPath: output.path)
        try WriteJob.claim(url)
        let job = WriteJob(url: url, window: markers, claimed: true)
        do {
            try await engine.start(job, request)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        await withTaskCancellationHandler {
            await job.whenFinished()
        } onCancel: {
            job.abandon()
        }
        return try job.receipt()
    }

    static func refusal(of error: Error, path: String) -> ToolError? {
        let nsError = error as NSError
        let code: Int32?
        if nsError.domain == NSPOSIXErrorDomain {
            code = Int32(nsError.code)
        } else if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
            underlying.domain == NSPOSIXErrorDomain
        {
            code = Int32(underlying.code)
        } else {
            code = nil
        }
        switch code {
        case EPERM?: return .macOSRefused(path: path)
        case EACCES?: return .filePermissionRefused(path: path)
        default:
            guard nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteNoPermissionError
            else { return nil }
            return .macOSRefused(path: path)
        }
    }
}
