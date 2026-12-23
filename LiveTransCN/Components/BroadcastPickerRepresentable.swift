import SwiftUI
import ReplayKit
import UIKit

/// SwiftUI wrapper around Apple's official RPSystemBroadcastPickerView.
/// Configures `showsMicrophoneButton = false` so users capture only livestream audio.
struct BroadcastPickerRepresentable: UIViewRepresentable {
    var preferredExtension: String = AppConstants.broadcastExtensionBundleID
    var buttonTint: UIColor = UIColor(red: 0.10, green: 0.82, blue: 0.60, alpha: 1.0)

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        picker.backgroundColor = .clear

        // Restyle the inner system button cleanly so it fits our custom dark pill CTA.
        if let button = picker.subviews.compactMap({ $0 as? UIButton }).first {
            button.imageView?.tintColor = buttonTint
            button.setImage(
                UIImage(
                    systemName: "record.circle.fill",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .bold)
                ),
                for: .normal
            )
            button.tintColor = buttonTint
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
        uiView.showsMicrophoneButton = false
    }
}
