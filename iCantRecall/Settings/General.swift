//
//  General.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 24/12/2026.
//

import SwiftUI
import UniformTypeIdentifiers

struct General: View {
    @State private var selectedApplicationPath: String?

    var body: some View {
        Form {
            Text("Exclude application")
            Button("Open") {
                let panel = NSOpenPanel()
                panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
                panel.allowedContentTypes = [.applicationBundle]
                panel.allowsMultipleSelection = false
                panel.canChooseDirectories = false
                panel.canChooseFiles = true

                if panel.runModal() == .OK, let url = panel.url {
                    selectedApplicationPath = url.path(percentEncoded: false)
                }
            }

            if let selectedApplicationPath {
                Text(selectedApplicationPath)
                    .textSelection(.enabled)
            }
        }
    }
}

#Preview {
    General()
}
