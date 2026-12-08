//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import JellyfinAPI
import MediaAccessibility
import MediaAccessibilityKit

/// System accessibility preferences augment server defaults, but explicit track choices always take precedence.
struct MediaPlaybackPreferences {

    var captions: CaptionPreferences
    var audio: AudibleMediaPreferences
    var languages: [String] = Locale.preferredLanguages
    /// Couchfin: the Jellyfin user's preferred audio language, ranked ahead of the device languages.
    var audioLanguagePreference: String?

    @MainActor
    static var current: Self {
        Self(
            captions: .current,
            audio: .current,
            audioLanguagePreference: Container.shared.currentUserSession()?.userData.configuration?.audioLanguagePreference
        )
    }

    /// Couchfin: the user's preferred audio language first, then the device languages.
    var audioLanguages: [String] {
        guard let preference = audioLanguagePreference?.trimmingCharacters(in: .whitespaces), preference.isNotEmpty else {
            return languages
        }

        return [preference] + languages
    }

    struct Selection: Equatable {

        var audio: Int?
        var subtitle: Int?
    }

    func selection(in source: MediaSourceInfo, audio explicitAudio: Int? = nil, subtitle explicitSubtitle: Int? = nil) -> Selection {
        let streams = source.mediaStreams ?? []
        let audioStreams = streams.filter { $0.type == .audio && $0.isExternal != true && ($0.index ?? -1) >= 0 }
        let subtitles = streams.filter { $0.type == .subtitle && $0.deliveryMethod != .drop && ($0.index ?? -1) >= 0 }
        let defaultAudio = audioStreams.first(property: \.index, equalTo: source.defaultAudioStreamIndex)

        // Couchfin: rank audio by language on the client instead of trusting the file's default track.
        let languageAudio = preferredLanguageAudio(in: audioStreams, defaultIndex: source.defaultAudioStreamIndex)

        // Wait for the server's language choice when its default audio index is not available yet.
        let preferredAudio = defaultAudio.flatMap { preferredAudio(in: audioStreams, default: languageAudio ?? $0) }
        let audioIndex = explicitAudio ?? preferredAudio?.index ?? languageAudio?.index ?? source.defaultAudioStreamIndex
        let audioLanguage = audioStreams.first(property: \.index, equalTo: audioIndex)?.language

        return Selection(
            audio: audioIndex,
            subtitle: explicitSubtitle ?? preferredSubtitle(
                in: subtitles,
                defaultIndex: source.defaultSubtitleStreamIndex,
                audioLanguage: audioLanguage
            )
        )
    }

    private func preferredAudio(in streams: [MediaStream], default fallback: MediaStream?) -> MediaStream? {
        guard audio.preferredCharacteristics.contains(MAMediaCharacteristicDescribesVideoForAccessibility as String) else {
            return nil
        }

        let preferredLanguages = fallback?.language.map { [$0] } ?? languages
        let candidates = streams.filter { $0.hasAudioDescriptionLabel && languageRank($0.language, in: preferredLanguages) != nil }

        return best(in: candidates, languages: preferredLanguages, defaultIndex: fallback?.index)
    }

    /// Couchfin: mpv `alang` value (alpha-3 and alpha-2 codes) so mpv itself starts on the preferred language
    /// when a file's tracks could not be read ahead of playback.
    var mpvAudioLanguages: String {
        var codes: [String] = []

        for language in audioLanguages {
            let identifier = Self.bibliographicCodes[language.lowercased()] ?? language
            guard let code = Locale.Language(identifier: identifier).languageCode, code.identifier != "und" else { continue }

            for value in [code.identifier(.alpha3), code.identifier(.alpha2)].compactMap(\.self) where !codes.contains(value) {
                codes.append(value)
            }
        }

        return codes.joined(separator: ",")
    }

    /// Couchfin: Jellyfin normally picks the default subtitle. For local files: off when the audio is in the
    /// user's first language (forced subtitles in that language still show), otherwise the best full subtitle
    /// in the user's languages.
    func localDefaultSubtitle(in streams: [MediaStream], audioLanguage: String?) -> Int {
        let subtitles = streams.filter { $0.type == .subtitle && ($0.index ?? -1) >= 0 }
        let preferred = captions.selectedLanguages.isEmpty ? audioLanguages : captions.selectedLanguages

        if let audioLanguage,
           let first = audioLanguages.first,
           let audioCode = languageCode(audioLanguage),
           audioCode == languageCode(first) {
            let forced = subtitles.filter { $0.isForced == true && languageRank($0.language, in: [audioLanguage]) != nil }
            return best(in: forced, languages: [audioLanguage], defaultIndex: nil)?.index ?? -1
        }

        let full = subtitles.filter { $0.isForced != true && languageRank($0.language, in: preferred) != nil }
        return best(in: full, languages: preferred, defaultIndex: nil)?.index ?? -1
    }

    /// Couchfin: the best main audio track in the user's languages. Commentary and audio-description tracks rank last.
    private func preferredLanguageAudio(in streams: [MediaStream], defaultIndex: Int?) -> MediaStream? {
        let languages = audioLanguages

        return streams.enumerated()
            .filter { languageRank($0.element.language, in: languages) != nil }
            .min { lhs, rhs in
                func rank(_ stream: MediaStream, offset: Int) -> [Int] {
                    [
                        languageRank(stream.language, in: languages) ?? Int.max,
                        stream.isCommentary || stream.hasAudioDescriptionLabel ? 1 : 0,
                        stream.index == defaultIndex ? 0 : 1,
                        stream.isDefault == true ? 0 : 1,
                        offset
                    ]
                }

                return rank(lhs.element, offset: lhs.offset).lexicographicallyPrecedes(rank(rhs.element, offset: rhs.offset))
            }?.element
    }

    func subtitleForReplay(in streams: [MediaStream], defaultIndex: Int?) -> Int? {
        let fullCaptions = streams.filter { $0.isForced != true }

        return best(
            in: fullCaptions.isEmpty ? streams : fullCaptions,
            languages: captions.selectedLanguages.isEmpty ? languages : captions.selectedLanguages,
            defaultIndex: defaultIndex
        )?.index
    }

    private func preferredSubtitle(in streams: [MediaStream], defaultIndex: Int?, audioLanguage: String?) -> Int? {
        // Missing stream metadata can be filled by the playback-info response. Leave negotiation to the server.
        guard streams.isNotEmpty else { return defaultIndex }

        let preferredLanguages = captions.selectedLanguages.isEmpty ? languages : captions.selectedLanguages
        let forced = streams.filter { $0.isForced == true }
        let forcedLanguages = audioLanguage.map { [$0] } ?? preferredLanguages

        let forcedIndex = best(
            in: forced.filter { languageRank($0.language, in: forcedLanguages) != nil },
            languages: forcedLanguages,
            defaultIndex: defaultIndex
        )?.index ?? -1

        switch captions.displayType {
        case .forcedOnly:
            return defaultIndex

        case .alwaysOn:
            return best(in: streams.filter { $0.isForced != true }, languages: preferredLanguages, defaultIndex: defaultIndex)?.index
                ?? forcedIndex

        case .automatic:
            guard let defaultIndex else { return nil }

            if defaultIndex == -1 || streams.contains(where: { $0.index == defaultIndex }) {
                return defaultIndex
            }

            guard let audioLanguage,
                  let primaryLanguage = preferredLanguages.first,
                  let audioCode = languageCode(audioLanguage),
                  let preferredCode = languageCode(primaryLanguage)
            else { return defaultIndex }
            guard audioCode != preferredCode else { return forcedIndex }

            let candidates = streams.filter { $0.isForced != true && languageRank($0.language, in: preferredLanguages) != nil }
            return best(in: candidates, languages: preferredLanguages, defaultIndex: defaultIndex)?.index ?? forcedIndex

        case .unknown:
            return defaultIndex
        }
    }

    private func best(in streams: [MediaStream], languages: [String], defaultIndex: Int?) -> MediaStream? {
        let prefersSDH = captions.displayType == .alwaysOn || captions.preferredCharacteristics.contains {
            $0 == MAMediaCharacteristicTranscribesSpokenDialogForAccessibility as String
                || $0 == MAMediaCharacteristicDescribesMusicAndSoundForAccessibility as String
        }

        return streams.enumerated()
            .min { lhs, rhs in
                func rank(_ stream: MediaStream, offset: Int) -> [Int] {
                    [
                        languageRank(stream.language, in: languages) ?? Int.max,
                        prefersSDH && stream.type == .subtitle && stream.isHearingImpaired == true ? 0 : 1,
                        stream.index == defaultIndex ? 0 : 1,
                        stream.isDefault == true ? 0 : 1,
                        offset
                    ]
                }

                return rank(lhs.element, offset: lhs.offset).lexicographicallyPrecedes(rank(rhs.element, offset: rhs.offset))
            }?.element
    }

    private func languageRank(_ language: String?, in preferences: [String]) -> Int? {
        guard let language, let code = languageCode(language) else { return nil }

        for (index, preference) in preferences.enumerated() {
            if Locale.canonicalLanguageIdentifier(from: language) == Locale.canonicalLanguageIdentifier(from: preference) {
                return index * 2
            }

            if code == languageCode(preference) {
                return index * 2 + 1
            }
        }

        return nil
    }

    /// Couchfin: Jellyfin can send ISO 639-2/B codes, which `Locale` does not resolve. Map them to 639-2/T.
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

    private func languageCode(_ identifier: String) -> String? {
        let identifier = Self.bibliographicCodes[identifier.lowercased()] ?? identifier
        let code = Locale.Language(identifier: identifier).languageCode
        guard let code, code.identifier != "und", code.identifier != "zxx" else { return nil }

        // Jellyfin uses ISO 639-2 codes while Apple normally supplies BCP-47 identifiers.
        return code.identifier(.alpha2) ?? code.identifier(.alpha3)
    }
}

extension MediaStream {

    /// Couchfin: commentary tracks are labelled only in their titles.
    var isCommentary: Bool {
        [title, displayTitle].compactMap(\.self).contains {
            $0.range(of: #"\bcommentar(y|ies)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// The SDK has no audio-description disposition. Use explicit metadata labels, never commentary or hearing-impaired flags.
    var hasAudioDescriptionLabel: Bool {
        [title, displayTitle].compactMap(\.self).contains {
            $0.range(
                of: #"\b(audio[ -]?description[s]?|audio[ -]?described|descriptive[ -]?audio|described[ -]?video)\b|(?:^|[\[(]| - )(?:AD|DVS)(?:$|[\])]| - )"#,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
        }
    }
}
