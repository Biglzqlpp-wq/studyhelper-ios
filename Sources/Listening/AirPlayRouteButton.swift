import SwiftUI
import AVKit
import UIKit

/// 系统 AirPlay 路由选择器。放进播放器工具条即可把声音送到 HomePod / Apple TV。
struct AirPlayRouteButton: UIViewRepresentable {
    var tint: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = tint
        view.activeTintColor = UIColor(hex: 0xC8102E)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = tint
    }
}