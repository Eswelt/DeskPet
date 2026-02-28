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

struct ChatBookmark: Identifiable, Equatable {
    let id: UUID
    let messageID: UUID
    var title: String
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
    @State private var bookmarks: [ChatBookmark] = []
    @State private var isDirectoryCollapsed = false
    @State private var editingBookmarkID: UUID? = nil
    @State private var editingBookmarkTitle = ""

    private let bottomAnchorID = "chat-bottom-anchor"

    var body: some View {
        ScrollViewReader { proxy in
            HStack(spacing: 0) {
                directoryPanel(proxy: proxy)
                .frame(width: isDirectoryCollapsed ? 46 : 220)
                .background(Color(NSColor.windowBackgroundColor).opacity(0.65))

                Divider()

                chatPanel(proxy: proxy)
            }
            .frame(minWidth: 760, minHeight: 680)
        }
    }

    @ViewBuilder
    private func directoryPanel(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if !isDirectoryCollapsed {
                    Text("目录")
                        .font(.headline)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isDirectoryCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: isDirectoryCollapsed ? "sidebar.left" : "sidebar.right")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            if isDirectoryCollapsed {
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        if bookmarks.isEmpty {
                            Text("暂无书签")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(bookmarks) { bookmark in
                                bookmarkRow(bookmark, proxy: proxy)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func bookmarkRow(_ bookmark: ChatBookmark, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            if editingBookmarkID == bookmark.id {
                TextField("目录名称", text: $editingBookmarkTitle, onCommit: {
                    commitRenameBookmark(bookmarkID: bookmark.id)
                })
                .textFieldStyle(.roundedBorder)
            } else {
                Button {
                    withAnimation {
                        proxy.scrollTo(bookmark.messageID, anchor: .top)
                    }
                } label: {
                    Text(bookmark.title)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            if editingBookmarkID == bookmark.id {
                Button("保存") {
                    commitRenameBookmark(bookmarkID: bookmark.id)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    startRenameBookmark(bookmark)
                } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                deleteBookmark(bookmarkID: bookmark.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func chatPanel(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 12) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(messages) { m in
                        messageRow(m)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(bottomAnchorID)
                }
                .padding()
            }
            .onAppear {
                scrollToBottom(proxy: proxy, animated: false)
            }
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(proxy: proxy, animated: true)
            }
            .onChange(of: messages.last?.text ?? "") { _, _ in
                scrollToBottom(proxy: proxy, animated: true)
            }

            inputBar
                .padding([.horizontal, .bottom])
        }
    }

    @ViewBuilder
    private func messageRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top) {
            if message.role == .assistant {
                VStack(alignment: .leading, spacing: 6) {
                    Text(message.text)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.leading)

                    Button {
                        toggleBookmark(for: message)
                    } label: {
                        Image(systemName: isBookmarked(message.id) ? "bookmark.fill" : "bookmark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .id(message.id)
                Spacer(minLength: 40)
            } else {
                Spacer(minLength: 40)
                Text(message.text)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
                    .padding(10)
                    .background(Color.accentColor.opacity(0.20))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .id(message.id)
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            Button(speechIO.isListening ? "Stop" : "Mic") {
                Task {
                    if speechIO.isListening {
                        speechIO.stopListening()
                        sttAnchor = nil
                        sttLen = 0
                        return
                    }

                    let ok = await speechIO.requestPermissions()
                    guard ok else { return }

                    speechIO.setLanguage(sttLang)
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
                    speechIO.stopListening()
                }

                sttAnchor = nil
                sttLen = 0
                messages.append(.init(role: .user, text: t))
                input = ""
                selection = NSRange(location: 0, length: 0)
            }
            .keyboardShortcut(.return, modifiers: [])
        }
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

    private func isBookmarked(_ messageID: UUID) -> Bool {
        bookmarks.contains { $0.messageID == messageID }
    }

    private func toggleBookmark(for message: ChatMessage) {
        guard message.role == .assistant else { return }
        if let idx = bookmarks.firstIndex(where: { $0.messageID == message.id }) {
            let removedID = bookmarks[idx].id
            bookmarks.remove(at: idx)
            if editingBookmarkID == removedID {
                editingBookmarkID = nil
                editingBookmarkTitle = ""
            }
            return
        }
        let bookmark = ChatBookmark(
            id: UUID(),
            messageID: message.id,
            title: makeBookmarkTitle(from: message.text)
        )
        bookmarks.append(bookmark)
    }

    private func makeBookmarkTitle(from text: String) -> String {
        let compact = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compact.isEmpty else { return "未命名回复" }
        return String(compact.prefix(6))
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
        if animated {
            withAnimation { action() }
        } else {
            action()
        }
    }

    private func startRenameBookmark(_ bookmark: ChatBookmark) {
        editingBookmarkID = bookmark.id
        editingBookmarkTitle = bookmark.title
    }

    private func commitRenameBookmark(bookmarkID: UUID) {
        let newName = editingBookmarkTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else {
            editingBookmarkID = nil
            editingBookmarkTitle = ""
            return
        }

        if let idx = bookmarks.firstIndex(where: { $0.id == bookmarkID }) {
            bookmarks[idx].title = String(newName.prefix(6))
        }
        editingBookmarkID = nil
        editingBookmarkTitle = ""
    }

    private func deleteBookmark(bookmarkID: UUID) {
        bookmarks.removeAll { $0.id == bookmarkID }
        if editingBookmarkID == bookmarkID {
            editingBookmarkID = nil
            editingBookmarkTitle = ""
        }
    }
}
