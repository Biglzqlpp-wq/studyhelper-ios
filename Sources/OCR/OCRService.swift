import Foundation
import ImageIO
import UIKit
import Vision

struct OCRLineResult: Identifiable {
    let text: String
    let confidence: Float

    var id: String { text }
}

struct OCRPassResult {
    let lines: [OCRLineResult]
    let meanConfidence: Float

    var text: String {
        lines.map(\.text).joined(separator: "\n")
    }

    var characterCount: Int { text.count }
}

enum OCRServiceError: LocalizedError {
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "图片无法解析"
        }
    }
}

/// 本机 OCR 始终比较原图与轻度增强图，不用增强结果覆盖原件。
/// 增强图明显变短时保留原图结果，避免为了“干净”而丢掉淡字和公式。
enum OCRService {
    static func recognizeOriginal(image: UIImage) async throws -> [String] {
        try await recognizePass(image: image).lines.map(\.text)
    }

    static func recognize(image: UIImage, preserveContrast: Bool = false) async throws -> [String] {
        try await recognizeDetailed(image: image, preserveContrast: preserveContrast).lines.map(\.text)
    }

    static func recognizeDetailed(image: UIImage,
                                  preserveContrast: Bool = false) async throws -> OCRPassResult {
        let original = try await recognizePass(image: image)
        guard let enhanced = await ScanEnhancer.enhancedImageAsync(from: image,
                                                                   preserveContrast: preserveContrast) else {
            return original
        }
        let improved = try await recognizePass(image: enhanced)
        return select(original: original, enhanced: improved)
    }

    static func select(original: OCRPassResult, enhanced: OCRPassResult) -> OCRPassResult {
        guard !enhanced.lines.isEmpty else { return original }
        guard !original.lines.isEmpty else { return enhanced }
        // 原件识别到的字符有 55% 都没了，大概率是增强误伤，而不是成功去噪。
        if Double(enhanced.characterCount) < Double(original.characterCount) * 0.55 {
            return original
        }
        let originalScore = Double(original.meanConfidence) * 100 + min(Double(original.characterCount), 2400) / 240
        let enhancedScore = improvedScore(enhanced)
        return enhancedScore >= originalScore ? enhanced : original
    }

    private static func improvedScore(_ result: OCRPassResult) -> Double {
        Double(result.meanConfidence) * 100 + min(Double(result.characterCount), 2400) / 240 + 1.5
    }

    private static func recognizePass(image: UIImage) async throws -> OCRPassResult {
        guard let cgImage = image.cgImage else { throw OCRServiceError.invalidImage }
        let orientation = cgOrientation(image.imageOrientation)

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { observation -> OCRLineResult? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    return OCRLineResult(text: candidate.string, confidence: candidate.confidence)
                }
                let confidence = lines.isEmpty ? 0 : lines.reduce(0) { $0 + $1.confidence } / Float(lines.count)
                continuation.resume(returning: OCRPassResult(lines: lines, meanConfidence: confidence))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.minimumTextHeight = 0.008

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func cgOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
