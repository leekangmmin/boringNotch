//
//  YouTubeMusicModels.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-14.
//

import Foundation

// MARK: - Configuration
struct YouTubeMusicConfiguration: Sendable {
    let baseURL: String
    let bundleIdentifier: String
    let reconnectDelay: ClosedRange<TimeInterval>
    let updateInterval: TimeInterval
    
    static let `default` = YouTubeMusicConfiguration(
        baseURL: "http://localhost:26538",
        bundleIdentifier: "com.github.th-ch.youtube-music",
        reconnectDelay: 1...60,
        updateInterval: 2.0
    )
}

// MARK: - API Models
struct AuthResponse: Decodable, Sendable {
    let accessToken: String
}

struct PlaybackResponse: Decodable, Sendable {
    let isPaused: Bool
    let title: String?
    let artist: String?
    let album: String?
    let elapsedSeconds: Double?
    let songDuration: Double?
    let imageSrc: String?
    let repeatMode: Int?
    let isShuffled: Bool?
    let volume: Double?
    let plainLyrics: String?
    let syncedLyrics: String?
}

// MARK: - WebSocket Message Types
enum WebSocketMessageType: String, Sendable {
    case playerInfo = "PLAYER_INFO"
    case videoChanged = "VIDEO_CHANGED"
    case playerStateChanged = "PLAYER_STATE_CHANGED"
    case positionChanged = "POSITION_CHANGED"
    case volumeChanged = "VOLUME_CHANGED"
    case repeatChanged = "REPEAT_CHANGED"
    case shuffleChanged = "SHUFFLE_CHANGED"
}

struct WebSocketMessage {
    let type: WebSocketMessageType
    let rawData: Data
    private let parsedJSON: [String: Any]?

    init?(from data: Data) {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        guard let typeString = json?["type"] as? String,
              let messageType = WebSocketMessageType(rawValue: typeString) else {
            return nil
        }

        self.type = messageType
        self.rawData = data
        self.parsedJSON = json
    }

    func extractData() -> [String: Any]? {
        parsedJSON
    }
}

// MARK: - Extensions
extension PlaybackResponse {
    static func from(websocketData: [String: Any]) -> PlaybackResponse? {
        let songData = websocketData["song"] as? [String: Any]
        
        let isPaused: Bool
        if let paused = songData?["isPaused"] as? Bool {
            isPaused = paused
        } else if let playing = websocketData["isPlaying"] as? Bool {
            isPaused = !playing
        } else {
            isPaused = true
        }
        
        let title = (songData?["title"] as? String) ??
                   (songData?["alternativeTitle"] as? String) ??
                   (websocketData["title"] as? String) ??
                   extractStringArray(from: songData, key: "titleRuns")
        let artist = (songData?["artist"] as? String)
            ?? extractArtist(from: songData)
            ?? (websocketData["artist"] as? String)
        let album = songData?["album"] as? String

        let elapsed = extractDouble(from: songData, key: "elapsedSeconds") ??
                     extractDouble(from: websocketData, key: "position")

        let duration = extractDouble(from: songData, key: "songDuration") ??
                      extractDouble(from: websocketData, key: "songDuration")
        
        let imageSrc = (songData?["imageSrc"] as? String) ?? (websocketData["imageSrc"] as? String)
        let isShuffled = (websocketData["shuffle"] as? Bool) ?? (songData?["isShuffled"] as? Bool)

        var repeatModeInt: Int? = nil
        if let repeatVal = websocketData["repeat"] as? String {
            switch repeatVal.uppercased() {
            case "NONE": repeatModeInt = 0
            case "ALL": repeatModeInt = 1
            case "ONE": repeatModeInt = 2
            default: break
            }
        } else if let repeatStr = songData?["repeat"] as? String {
            switch repeatStr.uppercased() {
            case "NONE": repeatModeInt = 0
            case "ALL": repeatModeInt = 1
            case "ONE": repeatModeInt = 2
            default: break
            }
        }
        
        let volume = extractDouble(from: websocketData, key: "volume") ?? extractDouble(from: songData, key: "volume")
        let plainLyrics = extractLyricsText(from: songData) ?? extractLyricsText(from: websocketData)
        let syncedLyrics = extractSyncedLyrics(from: songData) ?? extractSyncedLyrics(from: websocketData)

        return PlaybackResponse(
            isPaused: isPaused,
            title: title,
            artist: artist,
            album: album,
            elapsedSeconds: elapsed,
            songDuration: duration,
            imageSrc: imageSrc,
            repeatMode: repeatModeInt,
            isShuffled: isShuffled,
            volume: volume,
            plainLyrics: plainLyrics,
            syncedLyrics: syncedLyrics
        )
    }
    
    func with(elapsedSeconds: Double) -> PlaybackResponse {
        PlaybackResponse(
            isPaused: isPaused,
            title: title,
            artist: artist,
            album: album,
            elapsedSeconds: elapsedSeconds,
            songDuration: songDuration,
            imageSrc: imageSrc,
            repeatMode: repeatMode,
            isShuffled: isShuffled,
            volume: volume,
            plainLyrics: plainLyrics,
            syncedLyrics: syncedLyrics
        )
    }
}

private func extractDouble(from dict: [String: Any]?, key: String) -> Double? {
    guard let dict = dict else { return nil }
    if let value = dict[key] as? Double {
        return value
    } else if let value = dict[key] as? Int {
        return Double(value)
    }
    return nil
}

private func extractStringArray(from dict: [String: Any]?, key: String) -> String? {
    guard let dict, let values = dict[key] as? [String] else { return nil }
    let joined = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    return joined.isEmpty ? nil : joined
}

private func extractArtist(from dict: [String: Any]?) -> String? {
    guard let dict else { return nil }
    if let artist = dict["author"] as? String, !artist.isEmpty { return artist }
    if let artist = dict["channelName"] as? String, !artist.isEmpty { return artist }
    if let artists = dict["artists"] as? [String] {
        let joined = artists.joined(separator: ", ")
        return joined.isEmpty ? nil : joined
    }
    if let artists = dict["artists"] as? [[String: Any]] {
        let names = artists.compactMap { ($0["name"] as? String) ?? ($0["artist"] as? String) }
        let joined = names.joined(separator: ", ")
        return joined.isEmpty ? nil : joined
    }
    return nil
}

private func extractLyricsText(from dict: [String: Any]?) -> String? {
    guard let dict else { return nil }
    if let plain = dict["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return plain
    }
    if let lyrics = dict["lyrics"] as? String, !lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return lyrics
    }
    if let lyrics = dict["lyrics"] as? [String] {
        let joined = lyrics.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }
    if let lines = dict["lines"] as? [[String: Any]] {
        let joined = lines.compactMap { ($0["text"] as? String) ?? ($0["line"] as? String) }.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }
    return nil
}

private func extractSyncedLyrics(from dict: [String: Any]?) -> String? {
    guard let dict else { return nil }
    if let synced = dict["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return synced
    }
    if let lrc = dict["lrc"] as? String, !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return lrc
    }
    if let lines = dict["lines"] as? [[String: Any]] {
        let lrc = lines.compactMap { line -> String? in
            let text = ((line["text"] as? String) ?? (line["line"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let seconds: Double?
            if let value = line["time"] as? Double { seconds = value }
            else if let value = line["time"] as? Int { seconds = Double(value) }
            else if let value = line["startTimeMs"] as? Double { seconds = value / 1000.0 }
            else if let value = line["startTimeMs"] as? Int { seconds = Double(value) / 1000.0 }
            else { seconds = nil }
            guard let seconds else { return nil }
            let minutes = Int(seconds) / 60
            let remaining = seconds.truncatingRemainder(dividingBy: 60)
            return String(format: "[%02d:%05.2f]%@", minutes, remaining, text)
        }.joined(separator: "\n")
        return lrc.isEmpty ? nil : lrc
    }
    return nil
}
