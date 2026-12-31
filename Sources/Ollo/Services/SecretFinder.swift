import CoreGraphics
import Foundation
import Vision

/// Spots things that should not leave the Mac in a screenshot. It can miss some, so the
/// user is told to check.
enum SecretDetector {
    /// What to hide. Where a pattern has a group, only the group is hidden.
    private static let patterns: [NSRegularExpression] = [
        // Email addresses.
        #"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#,
        // Keys and tokens with a recognisable start.
        #"\b(?:sk|pk|rk)[-_][A-Z0-9_\-]{16,}"#,
        #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Z0-9]{20,}"#,
        #"\bgithub_pat_[A-Z0-9_]{20,}"#,
        #"\bAKIA[0-9A-Z]{16}\b"#,
        #"\bAIza[0-9A-Z_\-]{30,}"#,
        #"\bxox[abprs]-[0-9A-Z\-]{10,}"#,
        #"\beyJ[A-Z0-9_\-]{8,}\.[A-Z0-9_\-]{8,}\.[A-Z0-9_\-]{8,}"#,
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
        // "password: hunter2", "API_KEY=…": the value, not the name.
        #"(?:password|passwd|pwd|secret|token|api[_\- ]?key)["']?\s*[:=]\s*["']?([^\s"',;]{4,})"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    private static let card = try? NSRegularExpression(pattern: #"\b\d(?:[ \-]?\d){12,18}\b"#)

    static func ranges(in line: String) -> [Range<String.Index>] {
        let everything = NSRange(line.startIndex..., in: line)
        var found: [Range<String.Index>] = []

        for pattern in patterns {
            for match in pattern.matches(in: line, range: everything) {
                let group = match.numberOfRanges > 1 ? 1 : 0
                if let range = Range(match.range(at: group), in: line) { found.append(range) }
            }
        }

        for match in card?.matches(in: line, range: everything) ?? [] {
            if let range = Range(match.range, in: line), passesLuhn(line[range]) {
                found.append(range)
            }
        }

        return found
    }

    /// The check digit every payment card number satisfies.
    static func passesLuhn(_ text: Substring) -> Bool {
        let digits = text.compactMap(\.wholeNumberValue)
        let sum = digits.reversed().enumerated().reduce(0) { total, item in
            let doubled = item.offset % 2 == 1 ? item.element * 2 : item.element
            return total + (doubled > 9 ? doubled - 9 : doubled)
        }
        return digits.count >= 13 && sum % 10 == 0
    }
}

/// Where the secrets are in a picture. Runs on this Mac only.
enum SecretFinder {
    /// In image pixels, origin top-left, with a little room around each.
    static func areas(in image: CGImage) throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])

        let width = CGFloat(image.width), height = CGFloat(image.height)

        return (request.results ?? []).flatMap { observation -> [CGRect] in
            guard let text = observation.topCandidates(1).first else { return [] }

            return SecretDetector.ranges(in: text.string).compactMap { range in
                guard let box = try? text.boundingBox(for: range)?.boundingBox else { return nil }
                let rect = CGRect(
                    x: box.minX * width, y: (1 - box.maxY) * height,
                    width: box.width * width, height: box.height * height)
                let room = rect.height * 0.25
                return rect.insetBy(dx: -room, dy: -room)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
    }
}
