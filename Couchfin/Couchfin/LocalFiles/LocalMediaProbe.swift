//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AVFoundation
import Foundation
import JellyfinAPI

/// Reads a local file's tracks before playback so the app can pick the audio language itself.
///
/// Stream indexes follow FFmpeg's stream order (track order in the container), which is how
/// `MediaTrackIndexMap.mpv` matches them to mpv tracks.
enum LocalMediaProbe {

    struct Result {

        var streams: [MediaStream] = []
        var durationSeconds: Double?
    }

    static func probe(_ url: URL) async -> Result {
        switch url.pathExtension.lowercased() {
        case "mkv", "mka", "mk3d", "webm":
            (try? MatroskaProbe.probe(url)) ?? Result()
        case "mp4", "m4v", "mov", "3gp", "3g2":
            await probeAVFoundation(url)
        default:
            // mpv's `alang` fallback picks the language for formats we cannot read ahead.
            Result()
        }
    }

    // MARK: - AVFoundation (MP4 / MOV)

    private static func probeAVFoundation(_ url: URL) async -> Result {
        let asset = AVURLAsset(url: url)
        var result = Result()

        if let duration = try? await asset.load(.duration), duration.isNumeric {
            result.durationSeconds = sanitizedDuration(duration.seconds)
        }

        guard let tracks = try? await asset.load(.tracks) else { return result }

        for (index, track) in tracks.enumerated() {
            let type: MediaStreamType

            switch track.mediaType {
            case .video: type = .video
            case .audio: type = .audio
            case .subtitle, .closedCaption: type = .subtitle
            default: continue
            }

            var stream = MediaStream()
            stream.index = index
            stream.type = type
            stream.isExternal = false

            let language = try? await track.load(.languageCode)
            stream.language = language.flatMap { $0 == "und" ? nil : $0 }
            stream.isDefault = await (try? track.load(.isEnabled)) ?? false

            if let metadata = try? await track.load(.commonMetadata),
               let titleItem = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierTitle).first {
                stream.title = try? await titleItem.load(.stringValue)
            }

            if let formats = try? await track.load(.formatDescriptions), let format = formats.first {
                stream.codec = codecName(fourCC: CMFormatDescriptionGetMediaSubType(format))
            }

            if let characteristics = try? await track.load(.mediaCharacteristics) {
                stream.isHearingImpaired = characteristics.contains(.transcribesSpokenDialogForAccessibility)
                if characteristics.contains(.describesVideoForAccessibility), stream.title == nil {
                    stream.title = "Audio Description"
                }
            }

            if type == .subtitle {
                stream.isTextSubtitleStream = stream.codec == "mov_text"
            }

            stream.displayTitle = LocalMediaProbe.displayTitle(for: stream)
            result.streams.append(stream)
        }

        return result
    }

    private static func codecName(fourCC: FourCharCode) -> String? {
        let bytes = [24, 16, 8, 0].map { UInt8((fourCC >> $0) & 0xFF) }
        let code = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces)

        switch code {
        case "avc1", "avc3": return "h264"
        case "hvc1", "hev1", "dvh1", "dvhe": return "hevc"
        case "av01": return "av1"
        case "mp4a": return "aac"
        case "ac-3": return "ac3"
        case "ec-3": return "eac3"
        case "alac": return "alac"
        case "Opus", "opus": return "opus"
        case "tx3g", "wvtt": return "mov_text"
        case "c608": return "eia_608"
        default: return code?.lowercased()
        }
    }

    /// Untrusted metadata: only finite, positive durations under ~115 days are used (`Duration.seconds` traps on NaN/inf).
    static func sanitizedDuration(_ seconds: Double) -> Double? {
        seconds.isFinite && seconds > 0 && seconds < 10_000_000 ? seconds : nil
    }

    // MARK: - Display

    static func displayTitle(for stream: MediaStream) -> String {
        var parts: [String] = []

        if let language = stream.language {
            let identifier = Locale.Language(identifier: language).languageCode?.identifier(.alpha2) ?? language
            parts.append(Locale.current.localizedString(forLanguageCode: identifier) ?? language)
        }

        if let title = stream.title, title.isNotEmpty, !parts.contains(title) {
            parts.append(title)
        }

        if let codec = stream.codec {
            parts.append(codec.uppercased())
        }

        if stream.isForced == true {
            parts.append("Forced")
        }

        return parts.isEmpty ? "Track \((stream.index ?? 0) + 1)" : parts.joined(separator: " - ")
    }
}

// MARK: - Matroska / WebM

/// Minimal EBML reader for the Segment Info and Tracks elements. It never reads cluster data.
enum MatroskaProbe {

    private enum ID {

        static let ebml: UInt32 = 0x1A45_DFA3
        static let segment: UInt32 = 0x1853_8067
        static let seekHead: UInt32 = 0x114D_9B74
        static let seek: UInt32 = 0x4DBB
        static let seekID: UInt32 = 0x53AB
        static let seekPosition: UInt32 = 0x53AC
        static let info: UInt32 = 0x1549_A966
        static let timecodeScale: UInt32 = 0x2AD7B1
        static let duration: UInt32 = 0x4489
        static let tracks: UInt32 = 0x1654_AE6B
        static let cluster: UInt32 = 0x1F43_B675
        static let trackEntry: UInt32 = 0xAE
        static let trackType: UInt32 = 0x83
        static let flagDefault: UInt32 = 0x88
        static let flagForced: UInt32 = 0x55AA
        static let flagHearingImpaired: UInt32 = 0x55AB
        static let flagVisualImpaired: UInt32 = 0x55AC
        static let flagCommentary: UInt32 = 0x55AF
        static let name: UInt32 = 0x536E
        static let language: UInt32 = 0x22B59C
        static let languageBCP47: UInt32 = 0x22B59D
        static let codecID: UInt32 = 0x86
        static let audio: UInt32 = 0xE1
        static let channels: UInt32 = 0x9F
    }

    struct ProbeError: Error {}

    /// Couchfin: where the bytes come from, a local file or ranges fetched from a network share.
    fileprivate protocol ByteSource {

        var length: UInt64 { get }

        func read(_ count: Int, at offset: UInt64) throws -> Data
    }

    private final class Reader: ByteSource {

        let handle: FileHandle
        let length: UInt64

        init(url: URL) throws {
            handle = try FileHandle(forReadingFrom: url)
            length = try handle.seekToEnd()
        }

        deinit {
            try? handle.close()
        }

        func read(_ count: Int, at offset: UInt64) throws -> Data {
            guard count >= 0, offset <= length, UInt64(count) <= length - offset else { throw ProbeError() }

            try handle.seek(toOffset: offset)
            guard let data = try handle.read(upToCount: count), data.count == count else { throw ProbeError() }

            return data
        }
    }

    /// Thrown by `RangeSource` for bytes it does not hold yet, so the caller can fetch them and parse again.
    struct NeedsBytes: Error {

        let offset: UInt64
        let count: Int
    }

    /// Bytes already fetched from a remote file.
    private struct RangeSource: ByteSource {

        let length: UInt64
        let chunks: [(offset: UInt64, data: Data)]

        func read(_ count: Int, at offset: UInt64) throws -> Data {
            guard count >= 0, offset <= length, UInt64(count) <= length - offset else { throw ProbeError() }

            for chunk in chunks where offset >= chunk.offset {
                let start = offset - chunk.offset
                if start + UInt64(count) <= UInt64(chunk.data.count) {
                    let lower = chunk.data.startIndex + Int(start)
                    return Data(chunk.data[lower ..< lower + count])
                }
            }

            throw NeedsBytes(offset: offset, count: count)
        }
    }
}

extension MatroskaProbe.ByteSource {

    /// Returns the element ID, its data size (nil when unknown), and the header length.
    func header(at offset: UInt64) throws -> (id: UInt32, size: UInt64?, headerLength: UInt64) {
        guard offset < length else { throw MatroskaProbe.ProbeError() }

        let head = try read(Int(min(12, length - offset)), at: offset)
        var cursor = 0
        guard let id = MatroskaProbe.readID(head, &cursor) else { throw MatroskaProbe.ProbeError() }

        let size = try MatroskaProbe.readSize(head, &cursor)
        return (id, size, UInt64(cursor))
    }
}

extension MatroskaProbe {

    /// Files can come from anywhere (AirDrop, shared folders), so every size and offset is untrusted.
    /// Metadata elements larger than this are rejected rather than read into memory.
    private static let maximumElementSize: UInt64 = 8 * 1024 * 1024
    /// Upper bound on top-level elements visited before giving up.
    private static let maximumElements = 4096

    private static func add(_ lhs: UInt64, _ rhs: UInt64) throws -> UInt64 {
        let (value, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else { throw ProbeError() }

        return value
    }

    /// Reads a metadata element's payload after checking it fits the file and the size cap.
    private static func payload(of size: UInt64?, at dataStart: UInt64, in reader: some ByteSource) throws -> Data {
        guard let size, size <= maximumElementSize, dataStart <= reader.length, size <= reader.length - dataStart else {
            throw ProbeError()
        }

        return try reader.read(Int(size), at: dataStart)
    }

    static func probe(_ url: URL) throws -> LocalMediaProbe.Result {
        try probe(source: Reader(url: url))
    }

    /// Couchfin: reads a remote file's tracks with a few range requests. Info and Tracks sit in the first
    /// megabytes of nearly every file; when Tracks follow the clusters, the SeekHead points at them.
    static func probe(
        length: UInt64,
        fetch: (_ offset: UInt64, _ count: Int) async throws -> Data
    ) async -> LocalMediaProbe.Result {
        let initialCount = Int(min(length, 2 * 1024 * 1024))
        guard let head = try? await fetch(0, initialCount) else { return LocalMediaProbe.Result() }

        var chunks: [(offset: UInt64, data: Data)] = [(0, head)]

        for _ in 0 ..< 4 {
            do {
                return try probe(source: RangeSource(length: length, chunks: chunks))
            } catch let needs as NeedsBytes {
                let count = Int(min(UInt64(max(needs.count, 1024 * 1024)), length - needs.offset))
                guard let data = try? await fetch(needs.offset, count) else { break }

                chunks.append((needs.offset, data))
            } catch {
                break
            }
        }

        return LocalMediaProbe.Result()
    }

    private static func probe(source reader: some ByteSource) throws -> LocalMediaProbe.Result {
        var offset: UInt64 = 0

        // EBML header, then the Segment.
        let ebml = try reader.header(at: offset)
        guard ebml.id == ID.ebml, let ebmlSize = ebml.size else { throw ProbeError() }

        offset = try add(add(offset, ebml.headerLength), ebmlSize)

        let segment = try reader.header(at: offset)
        guard segment.id == ID.segment else { throw ProbeError() }

        let segmentStart = try add(offset, segment.headerLength)
        let segmentEnd = segment.size.flatMap { size in
            let (end, overflow) = segmentStart.addingReportingOverflow(size)
            return overflow ? nil : min(end, reader.length)
        } ?? reader.length

        var result = LocalMediaProbe.Result()
        var timecodeScale: Double = 1_000_000
        var rawDuration: Double?
        var tracksPosition: UInt64?
        var foundTracks = false

        offset = segmentStart
        var visited = 0
        var jumpedToTracks = false

        while offset < segmentEnd, !foundTracks, visited < maximumElements {
            visited += 1

            let element = try reader.header(at: offset)
            let dataStart = try add(offset, element.headerLength)

            switch element.id {
            case ID.seekHead:
                let data = try payload(of: element.size, at: dataStart, in: reader)

                if let position = seekPosition(for: ID.tracks, in: data) {
                    let (target, overflow) = segmentStart.addingReportingOverflow(position)
                    if !overflow, target < segmentEnd {
                        tracksPosition = target
                    }
                }

            case ID.info:
                let data = try payload(of: element.size, at: dataStart, in: reader)
                for (id, value) in children(of: data) {
                    if id == ID.timecodeScale {
                        timecodeScale = Double(uint(value))
                    }
                    if id == ID.duration {
                        rawDuration = float(value)
                    }
                }

            case ID.tracks:
                result.streams = try parseTracks(payload(of: element.size, at: dataStart, in: reader))
                foundTracks = true

            case ID.cluster:
                // Tracks come after the clusters in this file. Jump there once via the SeekHead.
                guard let tracksPosition, tracksPosition > offset, !jumpedToTracks else {
                    offset = segmentEnd
                    continue
                }

                jumpedToTracks = true
                offset = tracksPosition
                continue

            default:
                break
            }

            guard let size = element.size else { break }

            offset = try add(dataStart, size)
        }

        if let rawDuration {
            result.durationSeconds = LocalMediaProbe.sanitizedDuration(rawDuration * timecodeScale / 1_000_000_000)
        }

        return result
    }

    private static func parseTracks(_ data: Data) -> [MediaStream] {
        var streams: [MediaStream] = []
        var index = 0

        for (id, entry) in children(of: data) where id == ID.trackEntry {
            defer { index += 1 }

            var stream = MediaStream()
            stream.index = index
            stream.isExternal = false
            stream.isDefault = true
            stream.isForced = false
            var language = "eng" // Matroska's default when the element is absent.
            var bcp47: String?
            var typeValue: UInt64 = 0
            var isCommentary = false
            var isVisualImpaired = false

            for (field, value) in children(of: entry) {
                switch field {
                case ID.trackType: typeValue = uint(value)

                case ID.flagDefault: stream.isDefault = uint(value) != 0

                case ID.flagForced: stream.isForced = uint(value) != 0

                case ID.flagHearingImpaired: stream.isHearingImpaired = uint(value) != 0

                case ID.flagVisualImpaired: isVisualImpaired = uint(value) != 0

                case ID.flagCommentary: isCommentary = uint(value) != 0

                case ID.name: stream.title = string(value)

                case ID.language: language = string(value) ?? language

                case ID.languageBCP47: bcp47 = string(value)

                case ID.codecID: stream.codec = codecName(string(value))

                case ID.audio:
                    for (audioField, audioValue) in children(of: value) where audioField == ID.channels {
                        stream.channels = Int(uint(audioValue))
                    }

                default: break
                }
            }

            switch typeValue {
            case 1: stream.type = .video
            case 2: stream.type = .audio
            case 17: stream.type = .subtitle
            default: continue
            }

            let resolvedLanguage = bcp47 ?? language
            stream.language = resolvedLanguage == "und" ? nil : resolvedLanguage

            // Carry the container flags into the title so the shared ranking sees them.
            if isCommentary, stream.title?.range(of: "commentary", options: .caseInsensitive) == nil {
                stream.title = [stream.title, "Commentary"].compactMap(\.self).joined(separator: " - ")
            }
            if isVisualImpaired, !stream.hasAudioDescriptionLabel {
                stream.title = [stream.title, "Audio Description"].compactMap(\.self).joined(separator: " - ")
            }

            if stream.type == .subtitle {
                stream.isTextSubtitleStream = ["subrip", "ass", "ssa", "webvtt", "text"].contains(stream.codec ?? "")
            }

            stream.displayTitle = LocalMediaProbe.displayTitle(for: stream)
            streams.append(stream)
        }

        return streams
    }

    private static func codecName(_ codecID: String?) -> String? {
        guard let codecID else { return nil }

        let known: [String: String] = [
            "V_MPEG4/ISO/AVC": "h264",
            "V_MPEGH/ISO/HEVC": "hevc",
            "V_AV1": "av1",
            "V_VP9": "vp9",
            "V_VP8": "vp8",
            "V_MPEG2": "mpeg2video",
            "A_AAC": "aac",
            "A_AC3": "ac3",
            "A_EAC3": "eac3",
            "A_DTS": "dts",
            "A_TRUEHD": "truehd",
            "A_FLAC": "flac",
            "A_OPUS": "opus",
            "A_VORBIS": "vorbis",
            "A_MPEG/L3": "mp3",
            "A_MPEG/L2": "mp2",
            "S_TEXT/UTF8": "subrip",
            "S_TEXT/ASS": "ass",
            "S_TEXT/SSA": "ssa",
            "S_TEXT/WEBVTT": "webvtt",
            "S_HDMV/PGS": "pgssub",
            "S_VOBSUB": "dvdsub",
            "S_DVBSUB": "dvbsub",
        ]

        if let name = known[codecID] {
            return name
        }
        if codecID.hasPrefix("A_AAC") {
            return "aac"
        }
        if codecID.hasPrefix("A_PCM") {
            return "pcm"
        }
        return codecID.lowercased()
    }

    // MARK: - EBML primitives

    private static func seekPosition(for target: UInt32, in seekHead: Data) -> UInt64? {
        for (id, seek) in children(of: seekHead) where id == ID.seek {
            var seekID: UInt64?
            var position: UInt64?

            for (field, value) in children(of: seek) {
                if field == ID.seekID {
                    seekID = uint(value)
                }
                if field == ID.seekPosition {
                    position = uint(value)
                }
            }

            if seekID == UInt64(target) {
                return position
            }
        }

        return nil
    }

    private static func children(of data: Data) -> [(UInt32, Data)] {
        let bytes = Data(data) // Rebase indexes to zero.
        var result: [(UInt32, Data)] = []
        var cursor = 0

        while cursor < bytes.count {
            guard let id = readID(bytes, &cursor),
                  // `try?` flattens: nil for a read error or an unknown size.
                  let size = try? readSize(bytes, &cursor),
                  size <= UInt64(bytes.count - cursor)
            else { break }

            result.append((id, bytes.subdata(in: cursor ..< cursor + Int(size))))
            cursor += Int(size)
        }

        return result
    }

    fileprivate static func readID(_ data: Data, _ cursor: inout Int) -> UInt32? {
        guard cursor < data.count else { return nil }

        let first = data[data.startIndex + cursor]
        let length = first.leadingZeroBitCount + 1
        guard length <= 4, cursor + length <= data.count else { return nil }

        var value: UInt32 = 0
        for i in 0 ..< length {
            value = (value << 8) | UInt32(data[data.startIndex + cursor + i])
        }
        cursor += length
        return value
    }

    /// Returns nil for an unknown size (all value bits set).
    fileprivate static func readSize(_ data: Data, _ cursor: inout Int) throws -> UInt64? {
        guard cursor < data.count else { throw ProbeError() }

        let first = data[data.startIndex + cursor]
        let length = first.leadingZeroBitCount + 1
        guard length <= 8, cursor + length <= data.count else { throw ProbeError() }

        var value = UInt64(first & (0xFF >> length))
        var allOnes = value == UInt64(0xFF >> length)
        for i in 1 ..< length {
            let byte = data[data.startIndex + cursor + i]
            allOnes = allOnes && byte == 0xFF
            value = (value << 8) | UInt64(byte)
        }
        cursor += length
        return allOnes ? nil : value
    }

    private static func uint(_ data: Data) -> UInt64 {
        data.reduce(0) { ($0 << 8) | UInt64($1) }
    }

    private static func float(_ data: Data) -> Double? {
        switch data.count {
        case 4: Double(Float(bitPattern: UInt32(truncatingIfNeeded: uint(data))))
        case 8: Double(bitPattern: uint(data))
        default: nil
        }
    }

    private static func string(_ data: Data) -> String? {
        let trimmed = data.prefix { $0 != 0 }
        let value = String(data: Data(trimmed), encoding: .utf8)?.trimmingCharacters(in: .whitespaces)
        return value?.isEmpty == false ? value : nil
    }
}
