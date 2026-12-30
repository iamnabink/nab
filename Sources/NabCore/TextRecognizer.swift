import Foundation
import Vision

/// Reads the text in an image with Apple's on-device recognition. Nothing leaves the Mac.
public enum TextRecognizer {
    /// Blocking: call from a background task. Returns "" when there's no text.
    public static func text(in image: Data) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(data: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
