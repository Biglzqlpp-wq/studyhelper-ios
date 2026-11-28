import SwiftUI
import UIKit

struct InkCanvas: UIViewRepresentable {
    var image: UIImage?
    var strokes: [InkStroke]
    var tool: InkTool
    var layerID: String
    var onFinishStroke: (InkStroke) -> Void

    func makeUIView(context: Context) -> InkCanvasUIView {
        let view = InkCanvasUIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        view.onFinishStroke = onFinishStroke
        view.image = image
        view.strokes = strokes
        view.tool = tool
        view.layerID = layerID
        return view
    }

    func updateUIView(_ view: InkCanvasUIView, context: Context) {
        view.onFinishStroke = onFinishStroke
        view.image = image
        view.strokes = strokes
        view.tool = tool
        view.layerID = layerID
        view.setNeedsDisplay()
    }
}

final class InkCanvasUIView: UIView {
    var image: UIImage?
    var strokes: [InkStroke] = [] {
        didSet { setNeedsDisplay() }
    }
    var tool = InkTool()
    var layerID = ""
    var onFinishStroke: ((InkStroke) -> Void)?

    private var activePoints: [InkPoint] = []
    private var activeStart: Date = Date()

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let page = pageRect
        UIColor.white.setFill()
        context.fill(page)
        image?.draw(in: page)
        InkRenderer.draw(strokes: strokes, in: page, context: context)
        if !activePoints.isEmpty {
            InkRenderer.draw(strokes: [activeStroke()], in: page, context: context)
        }
        context.setStrokeColor(UIColor.black.withAlphaComponent(0.18).cgColor)
        context.setLineWidth(1)
        context.stroke(page)
    }

    private var pageRect: CGRect {
        guard let image else { return bounds.insetBy(dx: 2, dy: 2) }
        return InkRenderer.pageRect(imageSize: image.size, in: bounds.insetBy(dx: 2, dy: 2))
    }

    private func normalized(_ touch: UITouch) -> InkPoint {
        let rect = pageRect
        let point = touch.location(in: self)
        let x = rect.width > 0 ? (point.x - rect.minX) / rect.width : 0
        let y = rect.height > 0 ? (point.y - rect.minY) / rect.height : 0
        let pressure: CGFloat
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            pressure = max(0.2, min(1.6, touch.force / touch.maximumPossibleForce * 1.6))
        } else {
            pressure = 0.65
        }
        return InkPoint(x: min(1, max(0, x)), y: min(1, max(0, y)), pressure: pressure)
    }

    private func activeStroke() -> InkStroke {
        InkStroke(id: "live", layerID: layerID,
                  colorHex: tool.colorHex,
                  alpha: tool.highlighter ? 0.32 : 1,
                  width: tool.highlighter ? tool.width * 4 : tool.width,
                  points: activePoints,
                  highlighter: tool.highlighter,
                  createdAt: activeStart)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        activeStart = Date()
        activePoints = [normalized(touch)]
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let events = event?.coalescedTouches(for: touch) ?? [touch]
        for item in events {
            let point = normalized(item)
            if let last = activePoints.last,
               abs(last.x - point.x) < 0.0006, abs(last.y - point.y) < 0.0006 {
                continue
            }
            activePoints.append(point)
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if let last = activePoints.last {
            let point = normalized(touch)
            if abs(last.x - point.x) > 0.0006 || abs(last.y - point.y) > 0.0006 {
                activePoints.append(point)
            }
        }
        guard !activePoints.isEmpty else { return }
        var stroke = activeStroke()
        stroke.id = "stroke-" + UUID().uuidString
        onFinishStroke?(stroke)
        activePoints = []
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activePoints = []
        setNeedsDisplay()
    }
}