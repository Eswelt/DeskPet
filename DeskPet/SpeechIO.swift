//
//  SpeechIO.swift
//  DeskPet
//
//  Created by Esther Li on 2/28/26.
//

import Foundation
import AVFoundation
import Speech

@MainActor
final class SpeechIO: NSObject, ObservableObject {
    enum SpeechLang: String, CaseIterable {
        case zh = "zh-CN"
        case en = "en-US"
        case de = "de-DE"
    }

    @Published var isListening: Bool = false

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    func setLanguage(_ lang: SpeechLang) {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: lang.rawValue))
    }

    func requestPermissions() async -> Bool {
        let micOK = await withCheckedContinuation { cont in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                cont.resume(returning: granted)
            }
        }

        let speechOK = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }

        return micOK && speechOK
    }

    func startListening(onPartial: @escaping (String) -> Void) throws {
        // ✅ 硬清理旧 session（解决 stop 后还回写的问题）
        stopListening()

        if recognizer == nil {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        }
        guard let recognizer, recognizer.isAvailable else { return }

        let auth = SFSpeechRecognizer.authorizationStatus()
        guard auth == .authorized else { return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        // ✅ 重新安装 tap
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            // 如果已经 stop，不再 append
            guard self.isListening else { return }
            self.request?.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()
        isListening = true

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            // ✅ stop 后不再回写
            guard self.isListening else { return }

            if let r = result {
                onPartial(r.bestTranscription.formattedString)
            }

            if error != nil || (result?.isFinal ?? false) {
                self.stopListening()
            }
        }
    }

    func stopListening() {
        // 允许重复调用
        isListening = false

        // ✅ 先停识别任务
        task?.cancel()
        task = nil

        // ✅ 结束 request
        request?.endAudio()
        request = nil

        // ✅ 移除 tap + 停 engine
        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)

        if audioEngine.isRunning {
            audioEngine.stop()
        }
    }
}
