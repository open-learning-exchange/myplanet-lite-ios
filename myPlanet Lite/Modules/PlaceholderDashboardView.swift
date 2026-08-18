import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct PlaceholderDashboardView: View {
    let title: String

    var body: some View {
        VStack(spacing: 16) {
            Text(title)
                .font(.headline)
                .foregroundColor(.black)
            Spacer()
        }
        .padding(.horizontal, 24)
    }
}
