import Vision
import CoreGraphics

/// OCR 文字识别服务（O-04）。基于 Apple Vision，**完全本地离线、不联网**（AGENTS.md §3/§4）。
/// 识别中英文，按视觉行顺序拼接结果。
final class OCRService {

    /// 识别图像中的文字，返回拼接后的文本（识别失败或无文字返回空串）。
    func recognizeText(in cgImage: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    NSLog("[SnapBoard] OCR 失败: \(error.localizedDescription)")
                    continuation.resume(returning: "")
                    return
                }

                let observations = request.results ?? []
                let text = observations
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
                continuation.resume(returning: text)
            }
        }
    }
}
