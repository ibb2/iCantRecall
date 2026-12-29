//
//  General.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 24/12/2026.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct General: View {
    @Binding var excludedIDs: Set<String>
    @State private var selection: Set<String> = []
    @State private var showingPicker = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                VStack(spacing: 0) {
                    appList
                    Divider()
                    controls
                }
                .onDeleteCommand { removeSelection() }
            } header: {
                Text("Exclude apps from screenshots")
            } footer: {
                Text("Windows from these apps are hidden in future screenshots. iCantRecall is always excluded.")
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.applicationBundle],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                addApps(urls)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .fileDialogDefaultDirectory(URL(filePath: "/Applications"))
        .alert("Couldn’t exclude apps", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var appList: some View {
        List(apps, selection: $selection) { app in
            HStack {
                if let url = app.url {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "app.dashed")
                        .frame(width: 20, height: 20)
                }
                Text(app.name).lineLimit(1)
            }
            .help(app.id)
        }
        .listStyle(.plain)
        .frame(height: 190)
        .overlay {
            if excludedIDs.isEmpty {
                Text("No apps excluded")
                    .foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button("Add apps", systemImage: "plus") {
                showingPicker = true
            }
            .help("Add apps to exclude")
            Divider().frame(height: 14)
            Button("Remove selected apps", systemImage: "minus", action: removeSelection)
                .disabled(selection.isEmpty)
                .help("Remove selected apps")
            Spacer()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .controlSize(.regular)
        .padding(6)
    }

    private var apps: [ExcludedApp] {
        excludedIDs.map { ExcludedApp(id: $0) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func addApps(_ urls: [URL]) {
        var ids = Set<String>()
        var invalid = [String]()
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty else {
                invalid.append(url.lastPathComponent)
                continue
            }
            if id != Bundle.main.bundleIdentifier { ids.insert(id) }
        }
        excludedIDs.formUnion(ids)
        selection = ids
        if !invalid.isEmpty {
            errorMessage = "Couldn’t identify " + invalid.joined(separator: ", ")
        }
    }

    private func removeSelection() {
        excludedIDs.subtract(selection)
        selection.removeAll()
    }
}

private struct ExcludedApp: Identifiable {
    let id: String
    let url: URL?
    let name: String

    init(id: String) {
        self.id = id
        url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        name = url?.deletingPathExtension().lastPathComponent ?? id
    }
}

#Preview {
    General(excludedIDs: .constant(["com.apple.Safari"]))
}
