import PhotosUI
import SwiftUI
import UIKit

@MainActor
final class AvatarCropProbe: ObservableObject {
    @Published var picked: UIImage?
    @Published var cropped: UIImage?
    @Published var scale: CGFloat = 1
    @Published var offset: CGSize = .zero
    @Published var status: String = "未选择图片"
    @Published var errorText: String?

    func reset() {
        picked = nil
        cropped = nil
        scale = 1
        offset = .zero
        status = "未选择图片"
        errorText = nil
    }

    func setImage(_ image: UIImage) {
        picked = image
        cropped = nil
        scale = 1
        offset = .zero
        status = "\(Int(image.size.width))×\(Int(image.size.height))，可拖动与双指缩放"
    }

    func crop(displaySide: CGFloat) {
        guard let picked else {
            status = "请先选择图片"
            return
        }
        let width = picked.size.width
        let height = picked.size.height
        guard width > 0, height > 0 else {
            status = "图片尺寸异常"
            return
        }
        let base = max(displaySide / width, displaySide / height)
        let factor = base * scale

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: displaySide, height: displaySide))
        let output = renderer.image { context in
            let cg = context.cgContext
            cg.translateBy(x: displaySide / 2 + offset.width, y: displaySide / 2 + offset.height)
            cg.scaleBy(x: factor, y: factor)
            picked.draw(in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
        }
        cropped = output
        status = "已裁剪为 \(Int(output.size.width))×\(Int(output.size.height))"
    }
}

struct PhotoPickerView: UIViewControllerRepresentable {
    @Binding var image: UIImage?

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(image: $image)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let image: Binding<UIImage?>

        init(image: Binding<UIImage?>) {
            self.image = image
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                return
            }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let picked = object as? UIImage else { return }
                DispatchQueue.main.async {
                    self.image.wrappedValue = picked
                }
            }
        }
    }
}
