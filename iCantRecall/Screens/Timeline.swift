//
//  Timeline.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 20/12/2026.
//

import Foundation
import SwiftUI

struct Timeline: View {
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(1...100, id: \.self) {
                    Text("Column \($0)")
                }
        .task {
            do {
                let database = try AppDatabase.shared.get()
                if let latest = try database.latestScreenshot() {
                    print("Latest screenshot: \(latest.url.lastPathComponent)")
                }
            } catch {
                print("Timeline database error: \(error)")
            }
        }
            }.padding(16)
        }
    }
}

#Preview {
    Timeline()
}
