import AVKit
import SwiftUI

/// The system AirPlay route picker, tinted for the dark player. AVPlayer hands
/// the stream to the system route on its own; this view only lets the user
/// choose the route, so there is no custom AirPlay logic to get wrong.
struct PlayerRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = true
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
