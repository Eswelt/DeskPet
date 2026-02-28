//
//  DeskPetApp.swift
//  DeskPet
//
//  Created by Esther Li on 2/27/26.
//

import SwiftUI
import SwiftData

@main
struct DeskPetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
