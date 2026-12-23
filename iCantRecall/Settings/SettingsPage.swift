//
//  SettingsPage.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 24/12/2026.
//

import SwiftUI

struct SettingsPage: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gear") {
                General()
            }
        }
        .frame(maxWidth: 350, minHeight: 150)
    }
}

#Preview {
    SettingsPage()
}
