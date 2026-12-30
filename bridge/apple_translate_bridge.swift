import Foundation
import FoundationModels
import Translation
import NaturalLanguage

enum Quality: String {
    case low
    case high
}

@available(macOS 26.4, *)
func translationStrategy(for quality: Quality) -> TranslationSession.Strategy {
    switch quality {
    case .low:
        return .lowLatency
    case .high:
        return .highFidelity
    }
}

@available(macOS 15.0, *)
func makeAvailability(quality: Quality) -> LanguageAvailability {
    if #available(macOS 26.4, *) {
        return LanguageAvailability(preferredStrategy: translationStrategy(for: quality))
    } else {
        return LanguageAvailability()
    }
}

@available(macOS 15.0, *)
func makeInstalledSession(
    source: Locale.Language,
    target: Locale.Language,
    quality: Quality
) -> TranslationSession {
    if #available(macOS 26.4, *) {
        return TranslationSession(
            installedSource: source,
            target: target,
            preferredStrategy: translationStrategy(for: quality)
        )
    } else {
        return TranslationSession(installedSource: source, target: target)
    }
}

func highFidelityFallbackReason() -> String? {
    guard #available(macOS 26.4, *) else {
        return "highFidelity needs macOS 26.4 or newer"
    }

    switch SystemLanguageModel.default.availability {
    case .available:
        return nil
    case .unavailable(.appleIntelligenceNotEnabled):
        return "Apple Intelligence is not enabled"
    case .unavailable(.deviceNotEligible):
        return "this Mac is not eligible for Apple Intelligence"
    case .unavailable(.modelNotReady):
        return "Apple Intelligence models are not ready yet"
    case .unavailable:
        return "Apple Intelligence is unavailable"
    }
}

@available(macOS 15.0, *)
@main
struct AppleTranslateBridgeMain {
    static func main() async {
        let rawArgs = Array(ProcessInfo.processInfo.arguments.dropFirst())
        var quality: Quality = .low
        var args: [String] = []
        var i = 0
        while i < rawArgs.count {
            if rawArgs[i] == "--quality", i + 1 < rawArgs.count {
                guard let parsed = Quality(rawValue: rawArgs[i + 1]) else {
                    fputs("error: invalid quality '\(rawArgs[i + 1])'\n", stderr)
                    exit(2)
                }
                quality = parsed
                i += 2
            } else {
                args.append(rawArgs[i])
                i += 1
            }
        }

        guard let cmd = args.first else {
            fputs("Usage: apple_translate_bridge [--quality low|high] <command> [args...]\n", stderr)
            exit(2)
        }

        switch cmd {
        case "fallback-reason":
            if let reason = highFidelityFallbackReason() {
                print(reason)
            }

        case "status":
            guard args.count >= 3 else { exit(2) }
            let src = Locale.Language(identifier: args[1])
            let dst = Locale.Language(identifier: args[2])
            let avail = makeAvailability(quality: quality)
            let status = await avail.status(from: src, to: dst)
            switch status {
            case .installed: print("installed")
            case .supported: print("supported")
            default: print("unsupported")
            }

        case "languages":
            let avail = makeAvailability(quality: quality)
            let langs = await avail.supportedLanguages
            var seen = Set<String>()
            for l in langs {
                let id = l.minimalIdentifier
                if !seen.contains(id) {
                    seen.insert(id)
                    print(id)
                }
            }

        case "detect":
            guard args.count >= 2 else { exit(2) }
            let text = args[1]
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            if let dominant = recognizer.dominantLanguage {
                let hypotheses = recognizer.languageHypotheses(withMaximum: 1)
                let conf = hypotheses[dominant] ?? 1.0
                print("\(dominant.rawValue)\t\(conf)")
            } else {
                print("en\t0.5")
            }

        case "prepare":
            guard args.count >= 3 else { exit(2) }
            let src = Locale.Language(identifier: args[1])
            let dst = Locale.Language(identifier: args[2])
            let session = makeInstalledSession(source: src, target: dst, quality: quality)
            do {
                try await session.prepareTranslation()
                print("ok")
            } catch {
                fputs("error: \(error.localizedDescription)\n", stderr)
                exit(1)
            }

        case "translate":
            guard args.count >= 4 else { exit(2) }
            let src = Locale.Language(identifier: args[1])
            let dst = Locale.Language(identifier: args[2])
            let text = args[3]
            let session = makeInstalledSession(source: src, target: dst, quality: quality)
            do {
                try await session.prepareTranslation()
                let response = try await session.translate(text)
                print(response.targetText)
            } catch {
                fputs("error: \(error.localizedDescription)\n", stderr)
                exit(1)
            }

        case "translate-batch":
            guard args.count >= 3 else { exit(2) }
            let src = Locale.Language(identifier: args[1])
            let dst = Locale.Language(identifier: args[2])
            let inputData = FileHandle.standardInput.readDataToEndOfFile()
            guard let texts = try? JSONDecoder().decode([String].self, from: inputData) else {
                fputs("error: invalid JSON array of strings on stdin\n", stderr)
                exit(2)
            }

            if texts.isEmpty {
                print("[]")
                return
            }

            let session = makeInstalledSession(source: src, target: dst, quality: quality)
            do {
                try await session.prepareTranslation()
                if texts.count == 1 {
                    let response = try await session.translate(texts[0])
                    let encoded = try JSONEncoder().encode([response.targetText])
                    FileHandle.standardOutput.write(encoded)
                    print("")
                } else {
                    let requests = texts.enumerated().map { idx, t in
                        TranslationSession.Request(sourceText: t, clientIdentifier: String(idx))
                    }
                    let responses = try await session.translations(from: requests)
                    let results = responses.map(\.targetText)
                    let encoded = try JSONEncoder().encode(results)
                    FileHandle.standardOutput.write(encoded)
                    print("")
                }
            } catch {
                fputs("error: \(error.localizedDescription)\n", stderr)
                exit(1)
            }

        default:
            fputs("Unknown command: \(cmd)\n", stderr)
            exit(2)
        }
    }
}
