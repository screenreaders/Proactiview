import AVFoundation
import Foundation

@MainActor
final class LocalTranscriptSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var chunker = TranscriptTextChunker()
    private var preferredVoiceIdentifier: String?
    private var selectedVoice: AVSpeechSynthesisVoice?
    private var speechRatePercent = 100
    private var volumePercent = 100
    private var lastReportedSpeakingState = false

    var onPlaybackActivity: ((Bool) -> Void)?
    var isSpeaking: Bool { synthesizer.isSpeaking }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func configure(
        languageCode: String,
        preferredVoiceIdentifier: String? = nil,
        speechRatePercent: Int = 100,
        volumePercent: Int = 100
    ) -> Bool {
        self.preferredVoiceIdentifier = preferredVoiceIdentifier
        self.speechRatePercent = min(200, max(50, speechRatePercent))
        self.volumePercent = min(100, max(0, volumePercent))
        let systemVoices = AVSpeechSynthesisVoice.speechVoices()
        let requestedVoice = preferredVoiceIdentifier.flatMap { identifier in
            systemVoices.first { $0.identifier == identifier }
        }
        if let requestedVoice,
           LocalTtsVoicePolicy.matchesLanguage(requestedVoice.language, languageCode: languageCode) {
            selectedVoice = requestedVoice
            return true
        }
        guard let fallback = LocalTtsVoicePolicy.selectAvailableVoice(
            voices: systemVoices.map { voice in
                // AVSpeechSynthesisVoice exposes available on-device voices, not a network flag.
                LocalVoiceDescriptor(
                    identifier: voice.identifier,
                    language: voice.language,
                    quality: voice.quality.rawValue
                )
            },
            languageCode: languageCode
        ) else {
            selectedVoice = nil
            return false
        }
        selectedVoice = systemVoices.first { $0.identifier == fallback.identifier }
        return selectedVoice != nil
    }

    func appendTranscript(_ fragment: String) {
        guard selectedVoice != nil else { return }
        speak(chunker.append(fragment))
    }

    func finishTurn() {
        speak(chunker.finishTurn())
    }

    func interrupt() {
        chunker.clear()
        synthesizer.stopSpeaking(at: .immediate)
        reportSpeakingState(false)
    }

    func stop() {
        interrupt()
        selectedVoice = nil
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        reportSpeakingState(true)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        reportSpeakingState(synthesizer.isSpeaking)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        reportSpeakingState(synthesizer.isSpeaking)
    }

    private func speak(_ chunks: [String]) {
        guard let selectedVoice else { return }
        for chunk in chunks where !chunk.isEmpty {
            let utterance = AVSpeechUtterance(string: chunk)
            utterance.voice = selectedVoice
            let rate = AVSpeechUtteranceDefaultSpeechRate * Float(speechRatePercent) / 100
            utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
            utterance.volume = Float(volumePercent) / 100
            synthesizer.speak(utterance)
        }
    }

    private func reportSpeakingState(_ isSpeaking: Bool) {
        guard lastReportedSpeakingState != isSpeaking else { return }
        lastReportedSpeakingState = isSpeaking
        onPlaybackActivity?(isSpeaking)
    }
}
