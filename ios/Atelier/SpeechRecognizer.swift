import AVFoundation
import Observation
import Speech

/// Dictée vocale native iOS en français (Speech + AVAudioEngine).
@Observable @MainActor
final class SpeechRecognizer {
    var enEcoute = false
    var erreur: String?

    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))

    func basculer(onTexte: @escaping @MainActor (String) -> Void) {
        if enEcoute {
            arreter()
        } else {
            Task { await demarrer(onTexte: onTexte) }
        }
    }

    func arreter() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        audioEngine = nil
        request = nil
        task = nil
        enEcoute = false
    }

    private func demarrer(onTexte: @escaping @MainActor (String) -> Void) async {
        erreur = nil
        guard let recognizer, recognizer.isAvailable else {
            erreur = "La dictée vocale est indisponible sur cet appareil."
            return
        }

        let speechOK = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
        guard speechOK else {
            erreur = "Autorise la reconnaissance vocale dans les réglages iOS."
            return
        }

        let micOK = await AVAudioApplication.requestRecordPermission()
        guard micOK else {
            erreur = "Autorise le micro dans les réglages iOS pour dicter."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else {
                erreur = "Aucun micro actif détecté."
                return
            }

            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }
            engine.prepare()
            try engine.start()

            audioEngine = engine
            request = req
            enEcoute = true

            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                if let result {
                    let texte = result.bestTranscription.formattedString
                    Task { @MainActor in onTexte(texte) }
                    if result.isFinal {
                        Task { @MainActor in self?.arreter() }
                    }
                } else if error != nil {
                    Task { @MainActor in self?.arreter() }
                }
            }
        } catch {
            arreter()
            self.erreur = "Impossible de démarrer la dictée : \(error.localizedDescription)"
        }
    }
}
