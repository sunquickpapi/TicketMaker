import UIKit
import Vision

/// On-device text recognition (Apple Vision). Nothing leaves the phone.
enum TextRecognizer {
    enum Failure: LocalizedError {
        case noImage
        var errorDescription: String? { "That image couldn't be read." }
    }

    static func text(from image: UIImage) async throws -> String {
        guard let cg = image.cgImage else { throw Failure.noImage }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false   // keep seat codes like F10 intact
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            try handler.perform([request])
            return TextRecognizer.assemble(request.results ?? [])
        }.value
    }

    /// Joins recognised pieces into lines, top to bottom. Pieces on the same visual row
    /// (e.g. "Date" and "Time" side by side) are joined with wide gaps so the parser
    /// treats them as columns.
    static func assemble(_ observations: [VNRecognizedTextObservation]) -> String {
        let pieces: [(text: String, box: CGRect)] = observations.compactMap { o in
            let candidates = o.topCandidates(3)
            guard let first = candidates.first else { return nil }
            // Vision often has the right reading ("F10") as 2nd/3rd guess when its 1st is "F1O".
            // Prefer the guess with the fewest letters stuck to digits; ties keep Vision's order.
            let best = candidates.min { TextRecognizer.confusion($0.string) < TextRecognizer.confusion($1.string) } ?? first
            return (best.string, o.boundingBox)
        }
        // Vision boxes are normalised with the origin at the bottom left.
        let sorted = pieces.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(text: String, box: CGRect)]] = []
        for piece in sorted {
            if let ref = rows.last?.first,
               abs(ref.box.midY - piece.box.midY) < min(ref.box.height, piece.box.height) * 0.6 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows
            .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "   ") }
            .joined(separator: "\n")
    }
}

extension TextRecognizer {
    /// Counts O/o/I/l sitting right next to a digit — likely misreads of 0 or 1.
    static func confusion(_ s: String) -> Int {
        let chars = Array(s)
        var n = 0
        for (i, c) in chars.enumerated() where "OoIl|".contains(c) {
            let prevDigit = i > 0 && chars[i - 1].isNumber
            let nextDigit = i + 1 < chars.count && chars[i + 1].isNumber
            if prevDigit || nextDigit { n += 1 }
        }
        return n
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
