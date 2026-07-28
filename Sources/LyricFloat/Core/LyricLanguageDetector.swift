import Foundation
import NaturalLanguage

struct LyricLanguageDetection: Equatable {
    let identifier: String
    let confidence: Double

    var isChinese: Bool {
        identifier.lowercased().hasPrefix("zh")
    }
}

enum LyricLanguageDetector {
    static func detect(
        texts: [String],
        minimumLetterCount: Int = 3,
        minimumConfidence: Double = 0.40
    ) -> LyricLanguageDetection? {
        let sample = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard letterCount(in: sample) >= minimumLetterCount else {
            return nil
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let best = recognizer.languageHypotheses(withMaximum: 3)
            .max(by: { $0.value < $1.value }),
              best.key != .undetermined,
              best.value >= minimumConfidence else {
            return nil
        }

        return LyricLanguageDetection(
            identifier: best.key.rawValue,
            confidence: Double(best.value)
        )
    }

    static func containsTranslatableText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard letterCount(in: trimmed) > 0 else { return false }
        return !containsHanCharacters(trimmed)
    }

    private static func letterCount(in text: String) -> Int {
        text.unicodeScalars.reduce(into: 0) { count, scalar in
            if scalar.properties.isAlphabetic {
                count += 1
            }
        }
    }

    private static func containsHanCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3400...0x4DBF,
                 0x4E00...0x9FFF,
                 0xF900...0xFAFF,
                 0x20000...0x2FA1F:
                return true
            default:
                return false
            }
        }
    }
}
