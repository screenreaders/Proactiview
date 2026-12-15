import AVFoundation
import Foundation

@MainActor
final class LocalTranscriptSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var chunker = TranscriptTextChunker()
    private var selectedVoice: AVSpeechSynthesisVoice?
    private var lastReportedSpeakingState = false

    var onPlaybackActivity: ((Bool) -> Void)?
    var isSpeaking: Bool { synthesizer.isSpeaking }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func configure(languageCode: String) -> Bool {
        let systemVoices = AVSpeechSynthesisVoice.speechVoices()
        let candidates = systemVoices.map { voice in
            // AVSpeechSynthesisVoice exposes available on-device voices, not a network flag.
            LocalVoiceDescriptor(
                identifier: voice.identifier,
                language: voice.language,
                quality: voice.quality.rawValue
            )
        }
        guard let selected = LocalTtsVoicePolicy.selectAvailableVoice(
            voices: candidates,
            languageCode: languageCode
        ) else {
            selectedVoice = nil
            return false
        }
        selectedVoice = systemVoices.first { $0.identifier == selected.identifier }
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
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            synthesizer.speak(utterance)
        }
    }

    private func reportSpeakingState(_ isSpeaking: Bool) {
        guard lastReportedSpeakingState != isSpeaking else { return }
        lastReportedSpeakingState = isSpeaking
        onPlaybackActivity?(isSpeaking)
    }
}
