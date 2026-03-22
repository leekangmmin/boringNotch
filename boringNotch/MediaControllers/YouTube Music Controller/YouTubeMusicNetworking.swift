//
//  YouTubeMusicNetworking.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-14.
//

import Foundation

// MARK: - HTTP Client
final class YouTubeMusicHTTPClient: ObservableObject {
    private let session: URLSession
    private let baseURL: String
    private static let decoder = JSONDecoder()
    private static let encoder = JSONEncoder()
    
    init(baseURL: String) {
        self.baseURL = baseURL
        
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - Authentication
    func authenticate() async throws -> String {
        guard let url = URL(string: "\(baseURL)/auth/boringNotch") else {
            throw YouTubeMusicError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let (data, response) = try await session.data(for: request)
        try validateResponse(response)

        let authResponse: AuthResponse = try Self.decoder.decode(AuthResponse.self, from: data)
        return authResponse.accessToken
    }
    
    // MARK: - Playback Info
    func getPlaybackInfo(token: String) async throws -> PlaybackResponse {
        let data = try await sendCommand(
            endpoint: "/song",
            method: "GET",
            token: token
        )
        return try Self.decoder.decode(PlaybackResponse.self, from: data)
    }

    // MARK: - Like / Favourites
    struct LikeStateResponse: Decodable, Sendable {
        let state: String?
    }

    struct LyricsResponse: Sendable {
        let plainLyrics: String
        let syncedLyrics: String
    }


    func getLikeState(token: String) async throws -> LikeStateResponse {
        let data = try await sendCommand(endpoint: "/like-state", method: "GET", token: token)
        return try Self.decoder.decode(LikeStateResponse.self, from: data)
    }

    func toggleLike(token: String) async throws -> Data {
        return try await sendCommand(endpoint: "/like", method: "POST", token: token)
    }

    func toggleDislike(token: String) async throws -> Data {
        return try await sendCommand(endpoint: "/dislike", method: "POST", token: token)
    }

    func getLyrics(token: String) async throws -> LyricsResponse? {
        let candidates = [
            "/lyrics",
            "/song/lyrics",
            "/current/lyrics",
            "/player/lyrics"
        ]

        for endpoint in candidates {
            do {
                let data = try await sendCommand(endpoint: endpoint, method: "GET", token: token)
                if let parsed = Self.parseLyricsResponse(data) {
                    return parsed
                }
            } catch YouTubeMusicError.httpError(let statusCode) where statusCode == 404 || statusCode == 405 {
                continue
            } catch {
                continue
            }
        }

        return nil
    }
    
    // MARK: - Commands
    func sendCommand(
        endpoint: String,
        method: String = "POST",
        body: (any Codable & Sendable)? = nil,
        token: String
    ) async throws -> Data {
        let request = try createAuthenticatedRequest(
            endpoint: "/api/v1\(endpoint)",
            method: method,
            body: body,
            token: token
        )
        
        let (data, response) = try await session.data(for: request)
        try validateResponse(response)
        
        return data
    }
    
    // MARK: - Private Helpers
    private func createAuthenticatedRequest(
        endpoint: String,
        method: String,
        body: (any Codable & Sendable)? = nil,
        token: String
    ) throws -> URLRequest {
        guard let url = URL(string: "\(baseURL)\(endpoint)") else {
            throw YouTubeMusicError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        if let body = body {
            request.httpBody = try Self.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        
        return request
    }
    
    private func validateResponse(_ response: URLResponse) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw YouTubeMusicError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200..<300:
            break
        case 401, 403:
            throw YouTubeMusicError.authenticationRequired
        default:
            throw YouTubeMusicError.httpError(httpResponse.statusCode)
        }
    }

    private static func parseLyricsResponse(_ data: Data) -> LyricsResponse? {
        guard let raw = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        func compact(_ value: String?) -> String {
            value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        func joinedLyrics(from array: [[String: Any]]) -> String {
            array
                .compactMap { entry in
                    (entry["text"] as? String)
                        ?? (entry["line"] as? String)
                        ?? (entry["lyrics"] as? String)
                }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }

        func lrc(from array: [[String: Any]]) -> String {
            array.compactMap { entry in
                let text = ((entry["text"] as? String) ?? (entry["line"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }

                let seconds: Double?
                if let value = entry["time"] as? Double { seconds = value }
                else if let value = entry["time"] as? Int { seconds = Double(value) }
                else if let value = entry["startTimeMs"] as? Double { seconds = value / 1000.0 }
                else if let value = entry["startTimeMs"] as? Int { seconds = Double(value) / 1000.0 }
                else if let value = entry["start"] as? Double { seconds = value }
                else if let value = entry["start"] as? Int { seconds = Double(value) }
                else { seconds = nil }

                guard let seconds else { return nil }
                let minutes = Int(seconds) / 60
                let remaining = seconds.truncatingRemainder(dividingBy: 60)
                return String(format: "[%02d:%05.2f]%@", minutes, remaining, text)
            }
            .joined(separator: "\n")
        }

        func parse(dictionary: [String: Any]) -> LyricsResponse? {
            let plain = compact(
                dictionary["plainLyrics"] as? String
                ?? dictionary["lyrics"] as? String
                ?? dictionary["text"] as? String
                ?? dictionary["body"] as? String
                ?? ((dictionary["song"] as? [String: Any]).flatMap { $0["plainLyrics"] as? String })
                ?? ((dictionary["song"] as? [String: Any]).flatMap { $0["lyrics"] as? String })
            )
            let syncedDirect = compact(
                dictionary["syncedLyrics"] as? String
                ?? dictionary["lrc"] as? String
                ?? dictionary["karaoke"] as? String
                ?? ((dictionary["song"] as? [String: Any]).flatMap { $0["syncedLyrics"] as? String })
                ?? ((dictionary["song"] as? [String: Any]).flatMap { $0["lrc"] as? String })
            )

            let lines = (dictionary["lines"] as? [[String: Any]])
                ?? (dictionary["events"] as? [[String: Any]])
                ?? (dictionary["lyricsLines"] as? [[String: Any]])
                ?? ((dictionary["song"] as? [String: Any])?["lines"] as? [[String: Any]])

            let plainFromLines = lines.map(joinedLyrics(from:)) ?? ""
            let syncedFromLines = lines.map(lrc(from:)) ?? ""

            let resolvedPlain = [plain, plainFromLines].first(where: { !$0.isEmpty }) ?? ""
            let resolvedSynced = [syncedDirect, syncedFromLines].first(where: { !$0.isEmpty }) ?? ""

            guard !resolvedPlain.isEmpty || !resolvedSynced.isEmpty else { return nil }
            return LyricsResponse(plainLyrics: resolvedPlain, syncedLyrics: resolvedSynced)
        }

        if let dictionary = raw as? [String: Any] {
            return parse(dictionary: dictionary)
        }

        if let array = raw as? [[String: Any]] {
            for entry in array {
                if let parsed = parse(dictionary: entry) {
                    return parsed
                }
            }
        }

        return nil
    }
}

// MARK: - WebSocket Client
actor YouTubeMusicWebSocketClient {
    private var task: URLSessionWebSocketTask?
    private let session: URLSession
    private let onMessage: @Sendable (Data) async -> Void
    private let onDisconnect: @Sendable () async -> Void
    
    var isConnected: Bool { task != nil }
    
    init(
        onMessage: @escaping @Sendable (Data) async -> Void,
        onDisconnect: @escaping @Sendable () async -> Void,
        session: URLSession = .shared
    ) {
        self.onMessage = onMessage
        self.onDisconnect = onDisconnect
        self.session = session
    }
    
    func connect(to url: URL, with token: String) async throws {
        await disconnect()
        
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        let newTask = session.webSocketTask(with: request)
        task = newTask
        newTask.resume()
        
        Task { await listenForMessages() }
    }
    
    func disconnect() async {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
    
    private func listenForMessages() async {
        guard let currentTask = task else { return }
        
        while !Task.isCancelled && task != nil {
            do {
                let message = try await currentTask.receive()
                
                let data: Data
                switch message {
                case .data(let d):
                    data = d
                case .string(let s):
                    data = s.data(using: .utf8) ?? Data()
                @unknown default:
                    continue
                }
                
                await onMessage(data)
            } catch {
                break
            }
        }
        task = nil
        await onDisconnect()
    }
}

// MARK: - WebSocket URL Helper
struct WebSocketURLBuilder {
    static func buildURL(from baseURL: String) -> URL? {
        guard var components = URLComponents(string: baseURL) else { return nil }

        switch components.scheme {
        case "http":
            components.scheme = "ws"
        case "https":
            components.scheme = "wss"
        default:
            break
        }

        components.path = "/api/v1/ws"
        return components.url
    }
}

// MARK: - Errors
enum YouTubeMusicError: Error, LocalizedError, Sendable {
    case invalidURL
    case invalidResponse
    case httpError(Int)
    case authenticationRequired
    case webSocketNotConnected
    case encodingFailed
    case decodingFailed
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidResponse:
            return "Invalid response"
        case .httpError(let code):
            return "HTTP error: \(code)"
        case .authenticationRequired:
            return "Authentication required"
        case .webSocketNotConnected:
            return "WebSocket not connected"
        case .encodingFailed:
            return "Failed to encode data"
        case .decodingFailed:
            return "Failed to decode data"
        }
    }
}
