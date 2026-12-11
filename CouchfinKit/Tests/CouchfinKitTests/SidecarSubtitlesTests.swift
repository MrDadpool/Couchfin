//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@testable import CouchfinKit
import Testing

struct SidecarSubtitlesTests {

    @Test
    func `same name and language suffixes`() {
        let siblings = [
            "Show S01E02.mkv",
            "Show S01E02.srt",
            "Show S01E02.en.srt",
            "show s01e02.eng.forced.SRT",
            "Show S01E02.English.SDH.ass",
            "Show S01E02.pt-BR.default.vtt",
            "Show S01E02.ger.srt",
            "Show S01E03.en.srt",
            "Show S01E02.nfo",
        ]
        let matches = SidecarSubtitles.matches(
            forVideo: "Show S01E02.mkv",
            siblings: siblings,
            folderVideos: ["Show S01E02.mkv", "Show S01E03.mkv"]
        )

        #expect(Set(matches.map(\.fileName)) == [
            "Show S01E02.en.srt",
            "Show S01E02.English.SDH.ass",
            "Show S01E02.ger.srt",
            "Show S01E02.pt-BR.default.vtt",
            "Show S01E02.srt",
            "show s01e02.eng.forced.SRT",
        ])

        let byName = Dictionary(uniqueKeysWithValues: matches.map { ($0.fileName, $0) })
        #expect(byName["Show S01E02.srt"]?.language == nil)
        #expect(byName["Show S01E02.en.srt"]?.language == "en")
        #expect(byName["Show S01E02.en.srt"]?.codec == "subrip")
        #expect(byName["show s01e02.eng.forced.SRT"]?.language == "eng")
        #expect(byName["show s01e02.eng.forced.SRT"]?.isForced == true)
        #expect(byName["Show S01E02.English.SDH.ass"]?.language == "en")
        #expect(byName["Show S01E02.English.SDH.ass"]?.isHearingImpaired == true)
        #expect(byName["Show S01E02.English.SDH.ass"]?.codec == "ass")
        #expect(byName["Show S01E02.pt-BR.default.vtt"]?.language == "pt-BR")
        #expect(byName["Show S01E02.pt-BR.default.vtt"]?.isDefault == true)
        #expect(byName["Show S01E02.ger.srt"]?.language == "deu")
    }

    @Test
    func `hi is Hindi alone and a flag after a language`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "Movie.mkv",
            siblings: ["Movie.hi.srt", "Movie.en.hi.srt"],
            folderVideos: ["Movie.mkv"]
        )
        let byName = Dictionary(uniqueKeysWithValues: matches.map { ($0.fileName, $0) })

        #expect(byName["Movie.hi.srt"]?.language == "hi")
        #expect(byName["Movie.hi.srt"]?.isHearingImpaired == false)
        #expect(byName["Movie.en.hi.srt"]?.language == "en")
        #expect(byName["Movie.en.hi.srt"]?.isHearingImpaired == true)
    }

    @Test
    func `leftover words become the title`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "Movie.mkv",
            siblings: ["Movie.en.Signs & Songs.ass"],
            folderVideos: ["Movie.mkv", "Other.mkv", "Third.mkv"]
        )

        #expect(matches.first?.language == "en")
        #expect(matches.first?.title == "Signs & Songs")
    }

    @Test
    func `single video folder takes any subtitle`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "Some.Movie.2024.1080p.mkv",
            siblings: ["Some.Movie.2024.1080p.mkv", "2_English.srt", "3_Spanish.srt"],
            folderVideos: ["Some.Movie.2024.1080p.mkv"]
        )

        #expect(matches.map(\.language) == ["en", "es"])
    }

    @Test
    func `unrelated subtitles are ignored when the folder has several videos`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "A.mkv",
            siblings: ["A.mkv", "B.mkv", "English.srt", "B.en.srt"],
            folderVideos: ["A.mkv", "B.mkv"]
        )

        #expect(matches.isEmpty)
    }

    @Test
    func `prefix must end at a dot`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "Show S01E1.mkv",
            siblings: ["Show S01E10.en.srt", "Show S01E1.en.srt"],
            folderVideos: ["Show S01E1.mkv", "Show S01E10.mkv"]
        )

        #expect(matches.map(\.fileName) == ["Show S01E1.en.srt"])
    }

    @Test
    func `title words are not read as languages`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "It.mkv",
            siblings: ["It (2017).en.srt"],
            folderVideos: ["It.mkv"]
        )

        #expect(matches.first?.language == "en")
        #expect(matches.first?.title == nil)
    }

    @Test
    func `macOS metadata files are ignored`() {
        let matches = SidecarSubtitles.matches(
            forVideo: "Movie.mkv",
            siblings: ["._Movie.mkv", "._English.srt", "English.srt"],
            folderVideos: ["Movie.mkv", "._Movie.mkv"]
        )

        #expect(matches.map(\.fileName) == ["English.srt"])
    }

    @Test
    func `a longer video name keeps its own subtitles`() {
        let siblings = ["Movie.en.srt", "Movie.Part2.en.srt", "Movie.Part2.srt"]
        let videos = ["Movie.mkv", "Movie.Part2.mkv"]

        #expect(SidecarSubtitles.matches(forVideo: "Movie.mkv", siblings: siblings, folderVideos: videos)
            .map(\.fileName) == ["Movie.en.srt"])
        #expect(
            Set(SidecarSubtitles.matches(forVideo: "Movie.Part2.mkv", siblings: siblings, folderVideos: videos).map(\.fileName))
                == ["Movie.Part2.en.srt", "Movie.Part2.srt"]
        )
    }
}
