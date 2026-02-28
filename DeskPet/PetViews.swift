//
//  PetViews.swift
//  DeskPet
//
//  Created by Esther Li on 2/27/26.
//

import SwiftUI
import AppKit

enum PetState: String, CaseIterable {
    case idle, busy, ocr, reminder, thinking, updated, visual
}

struct PetWidgetView: View {
    var onTap: () -> Void

    @State private var state: PetState = .idle
    @State private var frame: Int = 0
    @State private var cachedFrames: [PetState: [URL]] = [:]
    @State private var didDebug = false

    // 速度调节 speed
    private let fps: Double = 5

    var body: some View {
        Group {
            if let img = currentImage() {
                Image(nsImage: img)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)
            } else {
                EmptyView()
            }
        }
        .frame(width: 88, height: 88)
        .background(Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .contextMenu {
            ForEach(PetState.allCases, id: \.self) { s in
                Button("Set \(s.rawValue)") {
                    state = s
                    frame = 0
                }
            }
        }
        .onAppear { buildCacheOnce(); startTimer() }
    }

    private func currentImage() -> NSImage? {
        guard let frames = cachedFrames[state], !frames.isEmpty else { return nil }
        let url = frames[frame % frames.count]
        return NSImage(contentsOf: url)
    }

    private func startTimer() {
        Timer.scheduledTimer(withTimeInterval: 1.0 / fps, repeats: true) { _ in
            let count = cachedFrames[state]?.count ?? 1
            frame = (frame + 1) % max(count, 1)
        }
    }

    private func buildCacheOnce() {
        guard !didDebug else { return }
        didDebug = true

        var cache: [PetState: [URL]] = [:]
        for s in PetState.allCases {
            let dir = "PNG/\(s.rawValue)"
            let urls = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: dir) ?? [])
                .sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending })
            cache[s] = urls
        }

        let totalInFolders = cache.values.reduce(0) { $0 + $1.count }
        if totalInFolders == 0 {
            let all = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            for s in PetState.allCases {
                let prefix = "\(s.rawValue)-"
                let grouped = all
                    .filter { $0.lastPathComponent.hasPrefix(prefix) }
                    .sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending })
                cache[s] = grouped
            }
        }

        cachedFrames = cache
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let role: Role
    let text: String

    enum Role {
        case user
        case assistant
    }
}

struct ChatView: View {
    @StateObject private var speechIO = SpeechIO()

    @State private var input = ""
    @State private var messages: [ChatMessage] = [
        .init(role: .assistant, text: "好久不见，星霖。")
    ]

    @State private var sttLang: SpeechIO.SpeechLang = .zh

    // CursorTextView 需要的 selection / height
    @State private var selection = NSRange(location: 0, length: 0)
    @State private var inputHeight: CGFloat = 28

    // 语音插入控制：锚点 + 上次 partial 长度
    @State private var sttAnchor: Int? = nil
    @State private var sttLen: Int = 0

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(messages) { m in
                        HStack(alignment: .top) {
                            if m.role == .assistant {
                                Text(m.text)
                                    .textSelection(.enabled)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 40)
                            } else {
                                Spacer(minLength: 40)
                                Text(m.text)
                                    .textSelection(.enabled)
                                    .multilineTextAlignment(.leading)
                                    .padding(10)
                                    .background(Color.accentColor.opacity(0.20))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
                .padding()
            }

            HStack(spacing: 8) {
                Button(speechIO.isListening ? "Stop" : "Mic") {
                    Task {
                        if speechIO.isListening {
                            // Stop：停止录音，不清空文本；提交这一段语音插入状态
                            speechIO.stopListening()
                            sttAnchor = nil
                            sttLen = 0
                            return
                        }

                        let ok = await speechIO.requestPermissions()
                        guard ok else { return }

                        speechIO.setLanguage(sttLang)

                        // 开始录音：以“当前光标位置”作为锚点
                        sttAnchor = selection.location
                        sttLen = 0

                        do {
                            try speechIO.startListening { partial in
                                guard speechIO.isListening else { return }
                                insertOrReplaceSTT(partial)
                            }
                        } catch {
                            print("Mic start error:", error.localizedDescription)
                        }
                    }
                }

                Picker("", selection: $sttLang) {
                    Text("中").tag(SpeechIO.SpeechLang.zh)
                    Text("EN").tag(SpeechIO.SpeechLang.en)
                    Text("DE").tag(SpeechIO.SpeechLang.de)
                }
                .labelsHidden()
                .frame(width: 60)

                CursorTextView(
                    text: $input,
                    selection: $selection,
                    height: $inputHeight,
                    minHeight: 28,
                    maxHeight: 120,
                    followCursor: speechIO.isListening
                )
                .frame(height: inputHeight)
                .fixedSize(horizontal: false, vertical: true)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))

                Button("Send") {
                    let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }

                    if speechIO.isListening {
                        speechIO.stopListening()  // Send 自动 stop
                    }

                    // Send：清空语音插入状态并清空文本
                    sttAnchor = nil
                    sttLen = 0

                    messages.append(.init(role: .user, text: t))
                    input = ""
                    selection = NSRange(location: 0, length: 0)
                }
                .keyboardShortcut(.return, modifiers: [])
            }
            .padding([.horizontal, .bottom])
        }
        .frame(minWidth: 520, minHeight: 680)
    }

    // 把 partial 插入到锚点处，并“覆盖更新”锚点处上一轮 partial（避免重复堆叠）
    private func insertOrReplaceSTT(_ partial: String) {
        let ns = input as NSString
        let anchorRaw = sttAnchor ?? selection.location
        let anchor = min(max(anchorRaw, 0), ns.length)

        let replaceLen = min(sttLen, ns.length - anchor)
        let replaceRange = NSRange(location: anchor, length: max(0, replaceLen))

        input = ns.replacingCharacters(in: replaceRange, with: partial)
        sttLen = (partial as NSString).length

        // 光标移动到插入段末尾（你继续说话就会在这里覆盖更新）
        selection = NSRange(location: anchor + sttLen, length: 0)
    }
}
