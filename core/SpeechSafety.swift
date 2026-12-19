import Foundation

// Adapted from Glide apps/macos/Glide/AppleSpeechTranscriptionProvider.swift
// (MIT, Shujan Shaikh). An error never promotes a partial to an executable final.
struct SpeechDelivery {
    private var hasRequestedFinalTranscript = false
    private var hasDeliveredFinalTranscript = false

    mutating func requestFinalTranscript() -> Bool {
        guard !hasRequestedFinalTranscript, !hasDeliveredFinalTranscript else { return false }
        hasRequestedFinalTranscript = true
        return true
    }

    mutating func deliverFinalTranscriptIfNeeded() -> Bool {
        guard !hasDeliveredFinalTranscript else { return false }
        hasDeliveredFinalTranscript = true
        return true
    }
}

/// A successful complete utterance or a healthy silence rollover resets this budget.
struct DriveRecovery {
    private var failures = 0

    mutating func nextDelay() -> Int? {
        guard failures < 2 else { return nil }
        failures += 1
        return failures == 1 ? 500 : 1_500
    }
}

// Swift port of OpenWhispr src/utils/dictionaryPromptCap.js and
// src/utils/dictionaryEchoFilter.js (MIT, OpenWhispr Team).
// Keep complete entries. These hints are only for local dictation review.
// User vocabulary must never bias a command, approval, wake word or Stop.
struct DictationHints {
    let terms: [String]

    init(_ spellings: [String], budget: Int = 550) {
        var retained = [String]()
        var length = 0
        for spelling in spellings {
            let next = length + spelling.utf16.count + (retained.isEmpty ? 0 : 2)
            guard next <= budget else { break }
            retained.append(spelling)
            length = next
        }
        terms = retained
    }

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
            .split(whereSeparator: \.isWhitespace)
    }

    func likelyEcho(_ text: String) -> Bool {
        guard !terms.isEmpty else { return false }
        let words = Self.words(text)
        guard !words.isEmpty else { return false }
        let sequence = terms.enumerated().flatMap { index, term in
            Self.words(term).map { (word: $0, index: index) }
        }
        let vocabulary = Set(sequence.map(\.word))
        let unique = Set(words)
        guard unique.intersection(vocabulary).count * 10 >= unique.count * 9 else { return false }
        var counts = [Substring: Int]()
        for word in words {
            counts[word, default: 0] += 1
            if counts[word] == 3 { return true }
        }
        guard text.contains(where: { ",、，".contains($0) }), words.count <= sequence.count else { return false }
        for start in 0...(sequence.count - words.count) {
            let end = start + words.count - 1
            guard sequence[end].index - sequence[start].index >= 2 else { continue }
            if sequence[start...end].map(\.word) == words { return true }
        }
        return false
    }
}
