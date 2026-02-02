//
//  SettingsView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            ThemePickerView()
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            IdentityListView()
                .tabItem {
                    Label("Identities", systemImage: "key")
                }

            ImportSSHConfigView()
                .tabItem {
                    Label("Import", systemImage: "square.and.arrow.down")
                }

            AccountSettingsView()
                .tabItem {
                    Label("Account", systemImage: "person.crop.circle")
                }
        }
        .frame(width: 600, height: 520)
    }
}
