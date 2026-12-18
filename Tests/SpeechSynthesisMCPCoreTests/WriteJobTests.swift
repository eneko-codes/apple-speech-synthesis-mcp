import AVFAudio
import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Write job")
struct WriteJobTests {

    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("speech-synthesis-job-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func buffer(
        frames: Int, sampleRate: Double = 22050, channels: AVAudioChannelCount = 1
    ) throws -> AVAudioPCMBuffer {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: channels,
                interleaved: false))
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(frames, 1))))
        buffer.frameLength = AVAudioFrameCount(frames)
        if let samples = buffer.floatChannelData {
            for channel in 0..<Int(channels) {
                for index in 0..<frames { samples[channel][index] = sinf(Float(index) / 10) }
            }
        }
        return buffer
    }

    private static func finish(_ job: WriteJob) {
        job.speechSynthesizer(AVSpeechSynthesizer(), didFinish: AVSpeechUtterance(string: "a"))
    }

    @Test("Buffers become one file whose length is read back from disk")
    func writesAndReadsBack() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 1000))
        job.receive(try Self.buffer(frames: 500))
        Self.finish(job)
        let receipt = try job.receipt()
        #expect(receipt.frames == 1500)
        #expect(receipt.sampleRate == 22050)
        #expect(receipt.channels == 1)
        #expect(receipt.path == url.path)
        #expect(receipt.bytes > 1500 * 4)
        #expect(try AVAudioFile(forReading: url).length == 1500)
        #expect(receipt.markers.isEmpty && receipt.markerTotal == 0)
    }

    @Test("A buffer without frames is skipped and a job with only those produces no file")
    func noAudio() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 0))
        Self.finish(job)
        #expect(throws: ToolError.noAudioProduced) { try job.receipt() }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A file that appeared since the check is never replaced")
    func neverOverwrites() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        try Data("keep".utf8).write(to: url)
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 100))
        Self.finish(job)
        #expect(throws: ToolError.outputExists(path: url.path)) { try job.receipt() }
        #expect(try Data(contentsOf: url) == Data("keep".utf8))
    }

    @Test("A change of audio format part-way through removes the partial file")
    func formatChange() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 100, sampleRate: 22050))
        job.receive(try Self.buffer(frames: 100, sampleRate: 44100))
        Self.finish(job)
        #expect(throws: ToolError.formatChanged(path: url.path)) { try job.receipt() }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    private static func markerJob(
        _ directory: URL, window: MarkerWindow
    ) throws -> WriteJob {
        let job = WriteJob(url: directory.appendingPathComponent("a.wav"), window: window)
        job.receive(try buffer(frames: 100))
        job.receive(
            markers: (0..<5).map {
                AVSpeechSynthesisMarker(
                    markerType: .word, forTextRange: NSRange(location: $0 * 2, length: 1),
                    atByteSampleOffset: $0 * 100)
            })
        job.receive(markers: [AVSpeechSynthesisMarker(bookmarkName: "here", atByteSampleOffset: 9)])
        finish(job)
        return job
    }

    @Test("Markers are counted from the first and only the requested page is kept")
    func markerWindow() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let receipt = try Self.markerJob(directory, window: MarkerWindow(offset: 1, limit: 2)).receipt()
        #expect(receipt.markerTotal == 6)
        #expect(receipt.markers.map(\.location) == [2, 4])
        #expect(receipt.markers.allSatisfy { $0.kind == "word" })
    }

    @Test("A bookmark marker keeps its name")
    func bookmarkMarker() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let receipt = try Self.markerJob(directory, window: MarkerWindow(offset: 4, limit: 5)).receipt()
        #expect(receipt.markers.map(\.kind) == ["word", "bookmark"])
        #expect(receipt.markers.last?.bookmarkName == "here")
        #expect(receipt.markers.last?.byteSampleOffset == 9)
    }

    @Test("Markers are ignored when none were asked for")
    func markersNotAsked() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let job = WriteJob(url: directory.appendingPathComponent("a.wav"), window: nil)
        job.receive(try Self.buffer(frames: 100))
        job.receive(markers: [AVSpeechSynthesisMarker(bookmarkName: "here", atByteSampleOffset: 9)])
        Self.finish(job)
        let receipt = try job.receipt()
        #expect(receipt.markerTotal == 0 && receipt.markers.isEmpty)
        #expect(!job.wantsMarkers)
    }

    @Test("Waiting returns once the synthesizer finished, also when it finished first")
    func waiting() async throws {
        let late = WriteJob(url: URL(fileURLWithPath: "/unused"), window: nil)
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            Self.finish(late)
        }
        await late.whenFinished()
        let early = WriteJob(url: URL(fileURLWithPath: "/unused"), window: nil)
        Self.finish(early)
        await early.whenFinished()
    }

    @Test("A job abandoned before the synthesizer ends removes its file when it ends")
    func abandonedBeforeTheEnd() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 100))
        job.abandon()
        #expect(FileManager.default.fileExists(atPath: url.path))
        Self.finish(job)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A job abandoned after the synthesizer ended removes its file at once")
    func abandonedAfterTheEnd() throws {
        let directory = try Self.folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("a.wav")
        let job = WriteJob(url: url, window: nil)
        job.receive(try Self.buffer(frames: 100))
        Self.finish(job)
        job.abandon()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
