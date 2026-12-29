//
//  SettingsPage.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 24/12/2026.
//

import SwiftUI

struct SettingsPage: View {
    @Bindable var capture: ScreenCapture

    var body: some View {
        TabView {
            Tab("General", systemImage: "gear") {
                General(excludedIDs: $capture.excludedApplicationIDs)
            }
        }
        .frame(width: 480, height: 360)
    }
}

#Preview {
    SettingsPage(capture: ScreenCapture(automaticallyCapture: false))
}
