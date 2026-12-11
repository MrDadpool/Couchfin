//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// A subtitle file found next to a video, with what its name says about it.
public struct SidecarSubtitleMatch: Sendable, Equatable {

    public var fileName: String
    /// Player codec name: `subrip`, `ass`, `ssa` or `vtt`.
    public var codec: String
    /// Language identifier as named in the file (`en`, `eng`, `pt-BR`), or the ISO 639-1 code for a language
    /// name (`English` → `en`). Nil when the name gives none.
    public var language: String?
    public var isForced: Bool
    public var isHearingImpaired: Bool
    public var isDefault: Bool
    /// Leftover words from the name that are not a language or a flag, such as "Signs & Songs".
    public var title: String?

    public init(
        fileName: String,
        codec: String,
        language: String? = nil,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isDefault: Bool = false,
        title: String? = nil
    ) {
        self.fileName = fileName
        self.codec = codec
        self.language = language
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isDefault = isDefault
        self.title = title
    }
}

/// Finds subtitle files that belong to a video by name, the way Jellyfin, Plex and VLC do:
/// `Movie.srt`, `Movie.en.srt`, `Movie.eng.forced.srt`, `Movie.English.SDH.srt`, `Movie.pt-BR.default.ass`.
/// In a folder with a single video, any subtitle file in it belongs to that video (`English.srt`, `2_English.srt`).
public enum SidecarSubtitles {

    /// Formats mpv opens with `sub-add`, by file extension.
    public static let codecs: [String: String] = [
        "srt": "subrip",
        "ass": "ass",
        "ssa": "ssa",
        "vtt": "vtt",
    ]

    public static func isSubtitleFile(_ fileName: String) -> Bool {
        codecs[(fileName as NSString).pathExtension.lowercased()] != nil
    }

    /// - Parameters:
    ///   - videoFileName: the video's file name, with its extension.
    ///   - siblings: file names in the same folder (anything; non-subtitles are ignored).
    ///   - folderVideos: file names of every video in the folder, this one included.
    public static func matches(
        forVideo videoFileName: String,
        siblings: [String],
        folderVideos: [String]
    ) -> [SidecarSubtitleMatch] {
        let base = stemKey(videoFileName)
        guard !base.isEmpty else { return [] }

        let videoBases = folderVideos.filter { !isHidden($0) }.map(stemKey)
        // `Movie.Part2.mkv` next to `Movie.mkv`: `Movie.Part2.en.srt` is the longer name's.
        let longerBases = Set(videoBases).filter { $0 != base && $0.hasPrefix(base + ".") }
        let isOnlyVideo = Set(videoBases).subtracting([base]).isEmpty
        let titleWords = Set(words(in: (videoFileName as NSString).deletingPathExtension).map { $0.lowercased() })

        return siblings
            .filter { !isHidden($0) && isSubtitleFile($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { name -> SidecarSubtitleMatch? in
                let ext = (name as NSString).pathExtension.lowercased()
                guard let codec = codecs[ext] else { return nil }

                let stem = (name as NSString).deletingPathExtension
                let lowered = stem.lowercased()

                if longerBases.contains(where: { lowered == $0 || lowered.hasPrefix($0 + ".") }) {
                    return nil
                }

                let tokens: [String]
                if lowered == base {
                    tokens = []
                } else if lowered.hasPrefix(base + ".") {
                    tokens = String(stem.dropFirst(base.count + 1))
                        .split(separator: ".")
                        .map(String.init)
                } else if isOnlyVideo {
                    // The movie's own title words (`It`, `No`) are not languages here.
                    tokens = words(in: stem).filter { !titleWords.contains($0.lowercased()) }
                } else {
                    return nil
                }

                return parse(tokens: tokens, fileName: name, codec: codec)
            }
    }

    /// macOS writes `._Name` metadata files on USB, exFAT and network drives; they are not media.
    public static func isHidden(_ fileName: String) -> Bool {
        fileName.hasPrefix(".")
    }

    private static func stemKey(_ fileName: String) -> String {
        (fileName as NSString).deletingPathExtension.lowercased()
    }

    /// Name words without brackets and bare numbers: `2_English (SDH)` → `English`, `SDH`.
    private static func words(in stem: String) -> [String] {
        stem
            .split(whereSeparator: { ".-_ ".contains($0) })
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty && !$0.allSatisfy(\.isNumber) }
    }

    private static func parse(tokens: [String], fileName: String, codec: String) -> SidecarSubtitleMatch {
        var match = SidecarSubtitleMatch(fileName: fileName, codec: codec)
        var leftover: [String] = []
        var hasHI = false

        for token in tokens {
            switch token.lowercased() {
            case "forced", "foreign":
                match.isForced = true
            case "sdh", "cc":
                match.isHearingImpaired = true
            case "default":
                match.isDefault = true
            case "hi":
                hasHI = true
            default:
                if match.language == nil, let language = languageIdentifier(token) {
                    match.language = language
                } else {
                    leftover.append(token)
                }
            }
        }

        // `.en.hi.srt` is hearing impaired; a lone `.hi.srt` is Hindi.
        if hasHI {
            if match.language == nil {
                match.language = "hi"
            } else {
                match.isHearingImpaired = true
            }
        }

        let title = leftover.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        match.title = title.isEmpty ? nil : title
        return match
    }

    /// A language code (`en`, `eng`, `ger`, `pt-BR`) or English language name (`English`, `Brazilian`).
    static func languageIdentifier(_ token: String) -> String? {
        let lowered = token.lowercased()

        if let name = languageNames[lowered] {
            return name
        }

        let parts = lowered.split(whereSeparator: { $0 == "-" || $0 == "_" })
        guard let first = parts.first, (2 ... 3).contains(first.count), first.allSatisfy(\.isLetter) else { return nil }

        let primary = bibliographicCodes[String(first)] ?? String(first)
        guard Locale.LanguageCode(primary).isISOLanguage else { return nil }

        // Keep a region or script (`pt-BR`, `zh-Hans`, `es-419`).
        if parts.count > 1 {
            let tail = token.split(whereSeparator: { $0 == "-" || $0 == "_" }).dropFirst().map(String.init)
            guard tail.allSatisfy({ (2 ... 4).contains($0.count) && $0.allSatisfy { $0.isLetter || $0.isNumber } }) else {
                return nil
            }

            return ([primary] + tail).joined(separator: "-")
        }

        return primary
    }

    /// ISO 639-2/B codes (`fre`, `ger`) that `Locale` does not resolve.
    private static let bibliographicCodes = [
        "alb": "sqi",
        "arm": "hye",
        "baq": "eus",
        "bur": "mya",
        "chi": "zho",
        "cze": "ces",
        "dut": "nld",
        "fre": "fra",
        "geo": "kat",
        "ger": "deu",
        "gre": "ell",
        "ice": "isl",
        "mac": "mkd",
        "mao": "mri",
        "may": "msa",
        "per": "fas",
        "rum": "ron",
        "slo": "slk",
        "tib": "bod",
        "wel": "cym",
    ]

    /// English language names, lowercased, to their ISO 639-1 code.
    private static let languageNames: [String: String] = {
        let english = Locale(identifier: "en_US")
        var names: [String: String] = [:]

        for code in Locale.LanguageCode.isoLanguageCodes where code.identifier.count == 2 {
            guard let name = english.localizedString(forLanguageCode: code.identifier)?.lowercased() else { continue }

            names[name] = code.identifier
        }

        names["brazilian"] = "pt-BR"
        names["castilian"] = "es-ES"
        names["latino"] = "es-419"
        names["flemish"] = "nl-BE"
        names["chinese"] = "zh"
        names["persian"] = "fa"
        return names
    }()
}
