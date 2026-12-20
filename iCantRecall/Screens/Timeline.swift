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
            }.padding(16)
        }
    }
}

#Preview {
    Timeline()
}
