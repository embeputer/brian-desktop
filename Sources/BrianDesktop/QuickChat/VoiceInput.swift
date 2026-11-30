#if os(macOS)
import AVFAudio
import Foundation
import Speech

/// Hold-to-talk speech input (from function): the microphone feeds Apple's
/// on-device speech recognizer, partial text streams into `transcript`.
@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var level: Float = 0
    @Published private(set) var isListening = false
    @Published private(set) var problem: String?

    /// Called once per session with the final text (possibly empty).
    var onFinished: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer()
    private var sink: BufferSink?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var finishing = false

    /// Starts listening. Returns false (and sets `problem`) if it cannot.
    @discardableResult
    func start() -> Bool {
        guard !isListening else { return true }
        problem = nil
        transcript = ""
        switch AVAudioApplication.shared.recordPermission {
        case .denied:
            problem = "Microphone access is off. Enable it in System Settings, Privacy & Security."
            return false
        case .undetermined:
            AVAudioApplication.requestRecordPermission { _ in }
            problem = "Allow the microphone, then hold Fn again."
            return false
        default:
            break
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .denied, .restricted:
            problem = "Speech recognition is off. Enable it in System Settings, Privacy & Security."
            return false
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { _ in }
            problem = "Allow speech recognition, then hold Fn again."
            return false
        default:
            break
        }
        guard let recognizer, recognizer.isAvailable else {
            problem = "Speech recognition isn't available right now."
            return false
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let sink = BufferSink(request: request)
        sink.onLevel = { [weak self] level in
            Task { @MainActor in self?.level = level }
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            problem = "No usable microphone input."
            return false
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            sink.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            problem = "Couldn't start the microphone: \(error.localizedDescription)"
            return false
        }

        self.sink = sink
        finishing = false
        isListening = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let result else { return }
            let text = result.bestTranscription.formattedString
            let isFinal = result.isFinal
            Task { @MainActor in
                guard let self else { return }
                if !text.isEmpty { self.transcript = text }
                if isFinal, self.finishing { self.complete() }
            }
        }
        return true
    }

    /// Stop the microphone and deliver the transcript once the recognizer settles.
    func finish() {
        guard isListening, !finishing else { return }
        finishing = true
        stopEngine()
        sink?.end()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.complete()
        }
    }

    func cancel() {
        guard isListening else { return }
        finishing = false
        stopEngine()
        sink?.end()
        task?.cancel()
        reset()
    }

    private func complete() {
        guard isListening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        task?.cancel()
        reset()
        onFinished?(text)
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        level = 0
    }

    private func reset() {
        timeout?.cancel()
        timeout = nil
        task = nil
        sink = nil
        finishing = false
        isListening = false
        level = 0
    }
}

/// Hands microphone buffers to the recognizer from the audio thread. After
/// `end` nothing is appended: appending after `endAudio` raises an exception.
private final class BufferSink: @unchecked Sendable {
    var onLevel: (@Sendable (Float) -> Void)?
    private let request: SFSpeechAudioBufferRecognitionRequest
    private let lock = NSLock()
    private var ended = false
    private var smoothed: Float = 0

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        if !ended { request.append(buffer) }
        lock.unlock()
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += channel[i] * channel[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        let raw = min(1, rms * 9)
        smoothed = raw > smoothed ? raw : smoothed * 0.9 + raw * 0.1
        onLevel?(smoothed)
    }

    func end() {
        lock.lock()
        if !ended {
            ended = true
            request.endAudio()
        }
        lock.unlock()
    }
}
#endif
