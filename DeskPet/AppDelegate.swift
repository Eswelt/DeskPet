//
//  Appdelegate.swift
//  DeskPet
//
//  Created by Esther Li on 2/27/26.
//

import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var petPanel: NSPanel!
    private var chatWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        setupPetPanel()
        setupChatWindow()
        petPanel.makeKeyAndOrderFront(nil)
    }
    
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hideChat()
        return false
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "DeskPet")

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Chat", action: #selector(toggleChat), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "Show/Hide Pet", action: #selector(togglePet), keyEquivalent: "p"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func setupPetPanel() {
        let root = PetWidgetView(onTap: { [weak self] in self?.toggleChat() })
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(x: 0, y: 0, width: 96, height: 96)

        petPanel = NSPanel(contentRect: host.frame,
                           styleMask: [.nonactivatingPanel, .borderless],
                           backing: .buffered,
                           defer: false)
        petPanel.contentView = host
        petPanel.level = .floating
        petPanel.isOpaque = false
        petPanel.backgroundColor = .clear
        petPanel.hasShadow = false
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        petPanel.isMovableByWindowBackground = true
    }

    private func setupChatWindow() {
        let host = NSHostingView(rootView: ChatView())
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 680)

        let w = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        w.title = "DeskPet"
        w.center()
        w.contentView = host

        w.isReleasedWhenClosed = false
        w.delegate = self
        
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        chatWindow = w
    }

    @objc private func toggleChat() {
        if chatWindow?.isVisible == true {
            hideChat()
        } else {
            showChat()
        }
    }

    private func showChat() {
        if chatWindow == nil { setupChatWindow() }
        guard let w = chatWindow else { return }

        // 让窗口回到“当前屏幕的可见区域”内
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            var f = w.frame

            // 如果窗口完全跑出可见区域，就把它放到屏幕中央
            let isOffscreen =
                f.maxX < visible.minX || f.minX > visible.maxX ||
                f.maxY < visible.minY || f.minY > visible.maxY

            if isOffscreen {
                f.origin.x = visible.midX - f.size.width / 2
                f.origin.y = visible.midY - f.size.height / 2
                w.setFrame(f, display: true)
            }
        }

        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func hideChat() {
        chatWindow?.orderOut(nil)
    }

    @objc private func togglePet() {
        if petPanel.isVisible { petPanel.orderOut(nil) }
        else { petPanel.makeKeyAndOrderFront(nil) }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
