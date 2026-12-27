import Foundation

// MARK: - Discovery & Auth

struct PingResponse: Decodable {
    let server_id: String
    let name: String
    let version: String
    let protocol_version: Int
    let min_client_protocol: Int?
    let multi_user: Bool?
    let capabilities: [String: Bool]?
}

struct ClientDevice: Decodable {
    let id: String
    let name: String
    let platform: String?
    let paired_at: String?
}

struct AuthTokenResponse: Decodable {
    let token: String
    let device: ClientDevice?
    let server_id: String
}

struct PairStartResponse: Decodable {
    let id: String
    let code: String
    let status: String?
    let expires_in: Int?
}

struct PairStatusResponse: Decodable {
    let id: String
    let status: String
    let token: String?
    let device: ClientDevice?
    let server_id: String?
}

struct ClientUser: Decodable {
    let id: Int64
    let username: String?
    let name: String
    let role: String
}

struct ClientCapabilities: Decodable {
    let settings: Bool?
    let manage_lists: String?
}

struct PlaybackExperience: Decodable {
    let policy: String
    let mode: String
    let can_change_mode: Bool?
}

struct ClientNetwork: Decodable {
    let home_url: String?
    let away_url: String?
    let can_transcode: Bool?
}

struct ClientMeResponse: Decodable {
    let user: ClientUser
    let can: ClientCapabilities?
    let server_id: String?
    let experience: PlaybackExperience?
    let network: ClientNetwork?
}

struct ErrorResponse: Decodable {
    let error: String?
    let message: String?
}

// MARK: - Library

struct ClientTrack: Codable, Identifiable, Hashable {
    let id: Int64
    let title: String
    let artist: String
    let album: String?
    let album_id: String?
    let duration_ms: Int64
    let format: String?
    let cover: String?
    let favorite: Bool?
    let added_ms: Int64?
    let track_no: Int?
    let disc_no: Int?
    let media_version: String?
    let source_kind: String?
    let folder_rel: String?
}

struct AlbumSummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String
    let cover: String?
    let tracks: Int
    let added_ms: Int64?
}

struct ArtistSummary: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let cover: String?
    let tracks: Int
    let albums: Int?
}

struct PlaylistSummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let source: String?
    let count: Int
    let cover: String?
    let read_only: Bool?
    let can_manage: Bool?
}

struct LibrarySyncResponse: Decodable {
    let version: Int64
    let latest_version: Int64
    let full_sync: Bool
    let has_more: Bool
    let next_cursor: Int64
    let tracks: [ClientTrack]
    let deleted_track_ids: [Int64]
    let albums: [AlbumSummary]
    let artists: [ArtistSummary]
    let playlists: [PlaylistSummary]
    let deleted_playlist_ids: [String]
    let catalog_tag: String?

    enum CodingKeys: String, CodingKey {
        case version, latest_version, full_sync, has_more, next_cursor, tracks
        case deleted_track_ids, albums, artists, playlists, deleted_playlist_ids, catalog_tag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int64.self, forKey: .version) ?? 0
        latest_version = try c.decodeIfPresent(Int64.self, forKey: .latest_version) ?? version
        full_sync = try c.decodeIfPresent(Bool.self, forKey: .full_sync) ?? false
        has_more = try c.decodeIfPresent(Bool.self, forKey: .has_more) ?? false
        next_cursor = try c.decodeIfPresent(Int64.self, forKey: .next_cursor) ?? 0
        tracks = try c.decodeIfPresent([ClientTrack].self, forKey: .tracks) ?? []
        deleted_track_ids = try c.decodeIfPresent([Int64].self, forKey: .deleted_track_ids) ?? []
        albums = try c.decodeIfPresent([AlbumSummary].self, forKey: .albums) ?? []
        artists = try c.decodeIfPresent([ArtistSummary].self, forKey: .artists) ?? []
        playlists = try c.decodeIfPresent([PlaylistSummary].self, forKey: .playlists) ?? []
        deleted_playlist_ids = try c.decodeIfPresent([String].self, forKey: .deleted_playlist_ids) ?? []
        catalog_tag = try c.decodeIfPresent(String.self, forKey: .catalog_tag)
    }
}

struct OnlineSong: Decodable, Hashable {
    let key: String
    let title: String?
    let artist: String?
    let album: String?
    let source: String?
    let origin: String?
    let cover: String?
    let duration_ms: Int64?
    let dead: String?
}

struct SearchResponse: Decodable {
    let tracks: [ClientTrack]?
    let artists: [ArtistSummary]?
    let albums: [AlbumSummary]?
    let online: [OnlineSong]?
}

struct LyricsResponse: Decodable {
    let lrc: String?
    let lyrics: String?
    let text: String?
    let translation: String?
    let tlyric: String?
    let offset_ms: Int64?
    let from: String?
    let choice: String?
    let origin: String?

    var rawLRC: String {
        for candidate in [lrc, lyrics, text] {
            if let value = candidate, !value.isEmpty { return value }
        }
        return ""
    }
    var offsetMS: Int64 { offset_ms ?? 0 }
}

struct PlaylistEntry: Decodable {
    let ref: String?
    let state: String?
    let track: ClientTrack?
    let key: String?
    let online: String?
    let title: String?
    let artist: String?
    let album: String?
    let cover: String?
    let duration_ms: Int64?
    let why: String?
}

struct PlaylistDetailResponse: Decodable {
    let list: PlaylistInfo?
    let entries: [PlaylistEntry]?
    let tracks: [ClientTrack]?
    let total: Int?
    let resume: PlaylistResume?
}

struct PlaylistInfo: Decodable {
    let id: String?
    let guid: String?
    let name: String?
    let description: String?
}

struct PlaylistResume: Decodable {
    let index: Int?
    let position_ms: Int64?
}

struct FavoritesResponse: Decodable {
    let tracks: [ClientTrack]?
    let entries: [PlaylistEntry]?
    let total: Int?
}

struct FavoriteToggleResponse: Decodable {
    let favorite: Bool?
    let track_id: Int64?
}

// MARK: - Unified Track

struct TFTrack: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let cover: String
    let durationMS: Int64
    let streamRef: String
    let isOnline: Bool
    var favorite: Bool
    let dead: String?

    init(id: String, title: String, artist: String, album: String, cover: String,
         durationMS: Int64, streamRef: String, isOnline: Bool, favorite: Bool, dead: String?) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.cover = cover
        self.durationMS = durationMS
        self.streamRef = streamRef
        self.isOnline = isOnline
        self.favorite = favorite
        self.dead = dead
    }

    init(track: ClientTrack) {
        self.init(
            id: "lib:\(track.id)",
            title: track.title,
            artist: track.artist,
            album: track.album ?? "",
            cover: track.cover ?? "",
            durationMS: track.duration_ms,
            streamRef: String(track.id),
            isOnline: false,
            favorite: track.favorite ?? false,
            dead: nil
        )
    }

    init(song: OnlineSong) {
        self.init(
            id: "online:\(song.key)",
            title: song.title ?? song.key,
            artist: song.artist ?? "",
            album: song.album ?? "",
            cover: song.cover ?? "",
            durationMS: song.duration_ms ?? 0,
            streamRef: "online:\(song.key)",
            isOnline: true,
            favorite: false,
            dead: song.dead
        )
    }

    init(entry: PlaylistEntry) {
        if let t = entry.track {
            self.init(track: t)
            return
        }
        let key = entry.key ?? entry.online ?? ""
        self.init(
            id: key.isEmpty ? "entry:\(entry.ref ?? UUID().uuidString)" : "online:\(key)",
            title: entry.title ?? "未知歌曲",
            artist: entry.artist ?? "",
            album: entry.album ?? "",
            cover: entry.cover ?? "",
            durationMS: entry.duration_ms ?? 0,
            streamRef: key.isEmpty ? (entry.ref ?? "") : "online:\(key)",
            isOnline: true,
            favorite: false,
            dead: entry.state == "missing" ? (entry.why ?? "暂不可播") : entry.why
        )
    }

    var formattedDuration: String {
        let seconds = max(0, Int(durationMS / 1000))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - Play Sessions

struct PlaySessionSource: Encodable {
    let type: String
    let songs: [PlaySessionSong]?
    let library: Bool?
    let favorites: Bool?
    let id: String?
    let q: String?
    let seed: String?

    static func songs(_ items: [TFTrack]) -> PlaySessionSource {
        PlaySessionSource(
            type: "songs",
            songs: items.map { PlaySessionSong(id: $0.isOnline ? nil : Int64($0.streamRef), online: $0.isOnline ? $0.streamRef : nil) },
            library: nil, favorites: nil, id: nil, q: nil, seed: nil
        )
    }

    static func library() -> PlaySessionSource {
        PlaySessionSource(type: "library", songs: nil, library: true, favorites: nil, id: nil, q: nil, seed: nil)
    }

    static func favorites() -> PlaySessionSource {
        PlaySessionSource(type: "favorites", songs: nil, library: nil, favorites: true, id: nil, q: nil, seed: nil)
    }

    static func list(_ id: String) -> PlaySessionSource {
        PlaySessionSource(type: "playlist", songs: nil, library: nil, favorites: nil, id: id, q: nil, seed: nil)
    }

    static func search(_ q: String) -> PlaySessionSource {
        PlaySessionSource(type: "search", songs: nil, library: nil, favorites: nil, id: nil, q: q, seed: nil)
    }
}

struct PlaySessionSong: Encodable {
    let id: Int64?
    let online: String?
}

struct PlaySessionCreateRequest: Encodable {
    let key: String
    let source: PlaySessionSource
    let mode: String?
    let track_id: Int64?
    let online: String?
}

struct PlaySessionOp: Encodable {
    let op: String
    let key: String?
    let slot: Int?
    let round: Int?
    let position_ms: Int64?
    let seq: Int64?
    let paused: Bool?
    let mode: String?
}

struct PlaySessionOpsRequest: Encodable {
    let rev: Int64
    let check: String?
    let ops: [PlaySessionOp]
}

struct PlaySessionResponse: Decodable {
    let id: String?
    let rev: Int64?
    let check: String?
    let step: String?
    let at: Int?
    let total: Int?
    let mode: String?
    let seq: Int64?
    let error: String?
    let message: String?
}
