import AVFoundation
import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKTempo

@Suite(.tags(.file))
class BpmAnalysisFileTests: TestCaseModel {
    /// Allow ±2 BPM tolerance for real-world audio detection due to lag quantization.
    private let bpmTolerance: Double = 2

    @Test func drumloop_60() async throws {
        let url = TestBundleResources.shared.counting_123456789bpm60_48k
        assert(url.exists)
        let bpm = try await BpmAnalysis(url: url).process()
        #expect(bpm?.isMultiple(of: 60, tolerance: bpmTolerance) == true)
    }

    @Test func tabla_109() async throws {
        let url = TestBundleResources.shared.tabla_wav
        let bpm = try await BpmAnalysis(url: url, options: .init(detection: .init(quality: .accurate))).process()
        #expect(bpm?.isMultiple(of: 109, tolerance: bpmTolerance) == true)
    }

    /// Tabla is ~4.39s, well under the 7.5s looping threshold (minimumDuration=15).
    /// This verifies that AudioFileScanner's in-memory looping produces enough
    /// material for BPM detection without creating temp files on disk.
    @Test func shortFile_tabla() async throws {
        let url = TestBundleResources.shared.tabla_wav
        let bpm = try await BpmAnalysis(url: url, options: .init(minimumDuration: 15)).process()
        #expect(bpm?.isMultiple(of: 109, tolerance: bpmTolerance) == true)
    }

    /// One read of a mono float file can return short, which removes time between the beats and
    /// raises the tempo.
    @Test func monoFloatFileKeepsItsTempo() async throws {
        let sampleRate = 44100.0
        let expected = 160.0
        let frameCount = Int(sampleRate * 30)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clicks-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)))
        let data = try #require(buffer.floatChannelData)
        let beat = sampleRate * 60 / expected
        for frame in 0 ..< frameCount {
            let sinceClick = Double(frame).truncatingRemainder(dividingBy: beat)
            data[0][frame] = Float(exp(-sinceClick / (sampleRate * 0.003)))
        }
        buffer.frameLength = buffer.frameCapacity
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)

        let bpm = try #require(try await BpmAnalysis(url: url).process())
        #expect(abs(bpm.rawValue - expected) < 0.5)
    }

    /// Pink noise has no rhythmic content - the analyzer should return nil.
    @Test func noTempo() async throws {
        let url = TestBundleResources.shared.pink_noise
        let bpm = try await BpmAnalysis(url: url).process()
        #expect(bpm == nil, "This file has no clear tempo but it is returning: \(String(describing: bpm))")
    }
    
    /// A single transient (cowbell hit) has no repeating rhythm. The default options loop the
    /// 2 s file to 15 s, which must not turn its length into a tempo.
    @Test func singleRhythmicHit() async throws {
        let url = TestBundleResources.shared.cowbell_wav
        let bpm = try await BpmAnalysis(url: url).process()
        #expect(bpm == nil, "This file has no clear tempo but it is returning: \(String(describing: bpm))")
    }

    @Test func mostLikely() async throws {
        let list: CountableResult<Bpm> = [
            Bpm(1)!,
            Bpm(2)!,
            Bpm(2)!,
            Bpm(3)!
        ]

        let result: Bpm = list.choose()!

        #expect(result == Bpm(2))
    }
}
