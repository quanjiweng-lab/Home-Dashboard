import AVFoundation
import CryptoKit
import Darwin
import Foundation

enum AnnouncementAudio {
    enum Failure: Error {
        case tooLong
        case unavailable
    }

    private nonisolated static let fingerprintAttribute = "com.quanjiweng.HomeDashboard.announcement"

    private nonisolated static let timingAttribute = "com.quanjiweng.HomeDashboard.announcementTiming"
    private nonisolated static let ringtoneLeadIn = 3
    private nonisolated static let mixVersion: UInt8 = 2

    nonisolated static var soundDirectory: URL {
        URL.libraryDirectory.appendingPathComponent("Sounds", isDirectory: true)
    }

    static func notificationSound(for id: UUID, text: String?, fallback: String) -> String {
        let filename = filename(for: id)
        if text != nil, FileManager.default.fileExists(atPath: soundDirectory.appendingPathComponent(filename).path) {
            return filename
        }
        return fallback
    }

    static func remove(for id: UUID) {
        try? FileManager.default.removeItem(at: soundDirectory.appendingPathComponent(filename(for: id)))
    }

    nonisolated static func ringtoneURL(named name: String) -> URL? {
        guard !name.isEmpty, name == (name as NSString).lastPathComponent else { return nil }
        let imported = soundDirectory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: imported.path) { return imported }
        return Bundle.main.url(forResource: name, withExtension: nil)
    }

    nonisolated static func notificationPlaybackDuration(for soundName: String) -> TimeInterval {
        guard !soundName.isEmpty else { return 0 }
        // The system may use its default alert when a named sound cannot be played.
        let estimatedDefaultDuration: TimeInterval = 2
        guard let url = ringtoneURL(named: soundName),
              ["aiff", "wav", "caf"].contains(url.pathExtension.lowercased()),
              let file = try? AVAudioFile(forReading: url) else { return estimatedDefaultDuration }

        let format = file.fileFormat
        let encoding = format.streamDescription.pointee.mFormatID
        guard [kAudioFormatLinearPCM, kAudioFormatAppleIMA4, kAudioFormatULaw, kAudioFormatALaw].contains(encoding),
              format.sampleRate > 0 else { return estimatedDefaultDuration }

        let duration = Double(file.length) / format.sampleRate
        return duration > 0 && duration < 30 ? duration : estimatedDefaultDuration
    }

    static func upgradeMix(for id: UUID, text: String?, ringtone: String, locale: Locale? = nil) async {
        guard !ringtone.isEmpty else { return }
        _ = try? await prepare(
            for: id, text: text, ringtone: ringtone, locale: locale ?? AppLanguage.currentLocale,
            upgradingExistingAudio: true
        )
    }

    @discardableResult
    static func prepare(
        for id: UUID, text: String?, ringtone: String, locale: Locale, upgradingExistingAudio: Bool = false
    ) async throws -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }

        let destination = soundDirectory.appendingPathComponent(filename(for: id))
        if upgradingExistingAudio, !needsMixUpgrade(at: destination) { return text }
        let ringtoneLeadIn = ringtone.isEmpty ? 0 : Self.ringtoneLeadIn
        let localeIdentifier = locale.identifier.replacingOccurrences(of: "_", with: "-")
        let language = switch localeIdentifier {
        case "en": "en-US"
        case "ja": "ja-JP"
        case "ko": "ko-KR"
        case "zh-Hans": "zh-CN"
        case "zh-Hant": "zh-TW"
        default: localeIdentifier
        }
        let ringtoneURL = ringtoneURL(named: ringtone)
        if !ringtone.isEmpty && ringtoneURL == nil { throw Failure.unavailable }

        let fingerprint = try await Task.detached(priority: .userInitiated) {
            try cacheFingerprint(text: text, ringtone: ringtone, ringtoneURL: ringtoneURL, language: language, ringtoneLeadIn: ringtoneLeadIn)
        }.value
        if hasFingerprint(fingerprint, at: destination) { return text }

        // Keep the staged CAF on the destination volume for atomic replacement.
        let temporary = soundDirectory.appendingPathComponent(".announcement-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let speech = temporary.appendingPathComponent("speech.caf")
        let mixed = temporary.appendingPathComponent("mixed.caf")

        try await synthesize(text: text, language: language, to: speech)
        try await Task.detached(priority: .userInitiated) {
            try mix(speech: speech, ringtone: ringtoneURL, to: mixed)
            var timingVersion = mixVersion
            _ = setxattr(mixed.path, timingAttribute, &timingVersion, 1, 0, 0)
            fingerprint.withUnsafeBytes { bytes in
                // Failure to store metadata only prevents the next save from reusing this file.
                _ = setxattr(mixed.path, fingerprintAttribute, bytes.baseAddress, bytes.count, 0, 0)
            }
        }.value

        if upgradingExistingAudio, !needsMixUpgrade(at: destination) { return text }
        guard rename(mixed.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return text
    }

    private static func needsMixUpgrade(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        var version: UInt8 = 0
        return getxattr(url.path, timingAttribute, &version, 1, 0, 0) != 1 || version < mixVersion
    }

    private nonisolated static func cacheFingerprint(
        text: String, ringtone: String, ringtoneURL: URL?, language: String, ringtoneLeadIn: Int
    ) throws -> Data {
        let ringtoneValues = try ringtoneURL?.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let modified = ringtoneValues?.contentModificationDate.map { String($0.timeIntervalSinceReferenceDate) } ?? ""
        let size = ringtoneValues?.fileSize.map(String.init) ?? ""
        // Increment the version when synthesis or mixing changes the generated sound.
        var fields = [String(mixVersion), text, ringtone, language, modified, size]
        if ringtoneLeadIn > 0 { fields.append(String(ringtoneLeadIn)) }
        let input = try JSONEncoder().encode(fields)
        return Data(SHA256.hash(data: input))
    }

    private static func hasFingerprint(_ fingerprint: Data, at url: URL) -> Bool {
        var stored = Data(count: fingerprint.count)
        let byteCount = stored.withUnsafeMutableBytes { bytes in
            getxattr(url.path, fingerprintAttribute, bytes.baseAddress, bytes.count, 0, 0)
        }
        return byteCount == fingerprint.count && stored == fingerprint
    }

    private static func filename(for id: UUID) -> String {
        "announcement-\(id.uuidString).caf"
    }

    private static func synthesize(text: String, language: String, to url: URL) async throws {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)

        let sink = SpeechFile(url: url)
        let timeout = Task {
            do {
                try await Task.sleep(for: .seconds(20))
            } catch {
                return
            }
            sink.finish(.failure(Failure.unavailable))
        }
        defer {
            timeout.cancel()
            if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        }
        try await withCheckedThrowingContinuation { continuation in
            sink.start(continuation)
            synthesizer.write(utterance, toBufferCallback: sink.consume)
        }
    }

    nonisolated static func mix(speech: URL, ringtone: URL?, to destination: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) else {
            throw Failure.unavailable
        }
        let voice = try loadPCM(from: speech, format: format)
        let bell = try ringtone.map { try loadPCM(from: $0, format: format) }
        let voiceLength = Int(voice.frameLength)
        let bellLength = Int(bell?.frameLength ?? 0)
        let leadInFrames = bell == nil ? 0 : Int(format.sampleRate) * ringtoneLeadIn
        let frameCount = leadInFrames + voiceLength
        guard Double(frameCount) / format.sampleRate < 30 else { throw Failure.tooLong }
        guard let mix = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let mixChannels = mix.floatChannelData, let voiceChannels = voice.floatChannelData else {
            throw Failure.unavailable
        }
        mix.frameLength = AVAudioFrameCount(frameCount)
        let bellChannels = bell?.floatChannelData

        let playedFrames = min(bellLength, leadInFrames)
        let channelCount = Int(format.channelCount)
        var bellGain: Float = 1
        var voiceGain: Float = 1
        if let bellChannels {
            let bellLevel = signalLevel(bellChannels, frames: playedFrames, channels: channelCount)
            let voiceLevel = signalLevel(voiceChannels, frames: voiceLength, channels: channelCount)
            if bellLevel.rms > 0, voiceLevel.rms > 0 {
                voiceGain = bellLevel.rms / voiceLevel.rms
                // Reserve peak headroom while keeping the matched levels proportional.
                let peak = max(bellLevel.peak, voiceLevel.peak * voiceGain)
                bellGain = min(1, 0.99 / peak)
                voiceGain *= bellGain
            }
        }

        for channel in 0..<channelCount {
            let destination = mixChannels[channel]
            if let ringtoneSamples = bellChannels?[channel] {
                for frame in 0..<playedFrames {
                    destination[frame] = ringtoneSamples[frame] * bellGain
                }
                destination.advanced(by: playedFrames).update(repeating: 0, count: leadInFrames - playedFrames)
            }
            let speechSamples = voiceChannels[channel]
            for frame in 0..<voiceLength {
                destination[leadInFrames + frame] = speechSamples[frame] * voiceGain
            }
        }

        let output = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16
        ])
        try output.write(from: mix)
    }

    nonisolated private static func signalLevel(
        _ samples: UnsafePointer<UnsafeMutablePointer<Float>>, frames: Int, channels: Int
    ) -> (rms: Float, peak: Float) {
        // Measure 20 ms blocks at 44.1 kHz and exclude quiet gaps from the RMS.
        var blocks: [(power: Double, count: Int)] = []
        var peak: Float = 0
        var maxPower = 0.0
        for start in stride(from: 0, to: frames, by: 882) {
            let end = min(start + 882, frames)
            var energy = 0.0
            for channel in 0..<channels {
                let channelSamples = samples[channel]
                for frame in start..<end {
                    let sample = channelSamples[frame]
                    peak = max(peak, abs(sample))
                    energy += Double(sample) * Double(sample)
                }
            }
            let count = (end - start) * channels
            let power = energy / Double(count)
            maxPower = max(maxPower, power)
            blocks.append((power, count))
        }

        var energy = 0.0
        var count = 0
        for block in blocks where block.power > maxPower * 0.001 {
            energy += block.power * Double(block.count)
            count += block.count
        }
        return (count == 0 ? 0 : Float(sqrt(energy / Double(count))), peak)
    }

    nonisolated private static func loadPCM(from url: URL, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        let inputFormat = file.processingFormat
        let sourceFrames = file.length
        let duration = Double(sourceFrames) / inputFormat.sampleRate
        guard duration.isFinite, duration > 0 else { throw Failure.unavailable }
        guard duration < 30 else { throw Failure.tooLong }
        let frameLimit = min(
            AVAudioFrameCount((duration * format.sampleRate).rounded(.up)),
            AVAudioFrameCount(30 * format.sampleRate) - 1
        )

        guard let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: 4096),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLimit),
              let converter = AVAudioConverter(from: inputFormat, to: format) else {
            throw Failure.unavailable
        }
        var readError: Error?
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { requestedFrames, status in
            do {
                let remaining = sourceFrames - file.framePosition
                guard remaining > 0 else {
                    status.pointee = .endOfStream
                    return nil
                }
                let frames = min(remaining, AVAudioFramePosition(min(requestedFrames, input.frameCapacity)))
                try file.read(into: input, frameCount: AVAudioFrameCount(frames))
                if input.frameLength == 0 {
                    status.pointee = .endOfStream
                    return nil
                }
                status.pointee = .haveData
                return input
            } catch {
                readError = error
                status.pointee = .noDataNow
                return nil
            }
        }
        if let readError { throw readError }
        if let conversionError { throw conversionError }
        guard status != .error, output.frameLength > 0 else { throw Failure.unavailable }
        return output
    }
}

nonisolated private final class SpeechFile: @unchecked Sendable {
    private let lock = NSLock()
    private let url: URL
    private var output: AVAudioFile?
    private var continuation: CheckedContinuation<Void, Error>?

    init(url: URL) {
        self.url = url
    }

    func start(_ continuation: CheckedContinuation<Void, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    func consume(_ audio: AVAudioBuffer) {
        lock.withLock {
            guard continuation != nil else { return }
            do {
                guard let pcm = audio as? AVAudioPCMBuffer else { throw AnnouncementAudio.Failure.unavailable }
                if pcm.frameLength == 0 {
                    guard (output?.framePosition ?? 0) > 0 else { throw AnnouncementAudio.Failure.unavailable }
                    complete(.success(()))
                    return
                }
                let file: AVAudioFile
                if let output {
                    file = output
                } else {
                    var settings = pcm.format.settings
                    settings[AVLinearPCMIsNonInterleaved] = false
                    file = try AVAudioFile(forWriting: url, settings: settings,
                                           commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                    output = file
                }
                let frames = Double(file.framePosition) + Double(pcm.frameLength)
                guard frames / pcm.format.sampleRate < 30 else { throw AnnouncementAudio.Failure.tooLong }
                try file.write(from: pcm)
            } catch {
                complete(.failure(error))
            }
        }
    }

    func finish(_ result: Result<Void, Error>) {
        lock.withLock { complete(result) }
    }

    private func complete(_ result: Result<Void, Error>) {
        output = nil
        continuation?.resume(with: result)
        continuation = nil
    }
}
