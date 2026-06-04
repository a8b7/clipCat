import Vision
import AppKit

@MainActor
struct OCRService {

    /// 从 Data 识别文字
    static func recognize(imageData: Data) -> String? {
        guard let image = NSImage(data: imageData),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return recognize(cgImage: cgImage)
    }

    /// 从 CGImage 识别文字，参考 Raycast ScreenOCR 实现
    static func recognize(cgImage: CGImage) -> String? {
        var recognizedText = ""

        let request = VNRecognizeTextRequest { request, _ in
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                return
            }
            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else {
                    continue
                }
                if !recognizedText.isEmpty {
                    recognizedText.append("\n")
                }
                recognizedText.append(candidate.string)
            }
        }
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true

        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            print("OCR error: \(error)")
            return nil
        }

        return recognizedText.isEmpty ? nil : recognizedText
    }
}
