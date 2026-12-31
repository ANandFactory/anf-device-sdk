import Foundation

public struct AnfActivateResult {
    public let status: String
    public let deviceId: String
    public let serial: String
    public let productId: String
}

public struct AnfBindResult {
    public let status: String
    public let deviceToken: String
    public let recoveryKey: String
    public let bindId: String
    public let deviceId: String
    public let serial: String
}

public struct AnfRecoverResult {
    public let deviceToken: String
    public let deviceId: String
    public let serial: String
}

public struct AnfDeviceSession {
    public let sessionToken: String
    public let endpoint: String
    public let service: String
    public let expiresAt: String
}

public enum AnfDeviceError: Error, LocalizedError {
    case httpError(statusCode: Int, message: String)
    case networkError(Error)
    case parseError(String)
    case alreadyActivated

    public var errorDescription: String? {
        switch self {
        case .httpError(let code, let msg): return "\(msg) (\(code))"
        case .networkError(let err): return err.localizedDescription
        case .parseError(let msg): return msg
        case .alreadyActivated: return "Device already activated (409)"
        }
    }
}

public class AnfDevice {
    public let baseURL: String
    public private(set) var token: String
    public private(set) var serial: String

    private let session: URLSession

    public init(baseURL: String, token: String, serial: String = "") {
        self.baseURL = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        self.token = token
        self.serial = serial
        self.session = URLSession(configuration: .default)
    }

    public static func activate(
        baseURL: String,
        serial: String,
        activationCode: String = "",
        token: String? = nil,
        completion: @escaping (Result<AnfActivateResult, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/activate"
        var body: [String: String] = ["serial": serial]
        if !activationCode.isEmpty { body["activation_code"] = activationCode }

        post(url: url, body: body, token: token) { result in
            switch result {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(.parseError("Invalid activate response")))
                    return
                }
                let dev = json["device"] as? [String: Any] ?? [:]
                let result = AnfActivateResult(
                    status: json["status"] as? String ?? dev["status"] as? String ?? "",
                    deviceId: dev["id"] as? String ?? "",
                    serial: dev["serial"] as? String ?? serial,
                    productId: dev["product_id"] as? String ?? ""
                )
                completion(.success(result))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    public static func bind(
        baseURL: String,
        serial: String,
        bindId: String,
        token: String,
        completion: @escaping (Result<AnfBindResult, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/bind"
        let body = ["serial": serial, "bind_id": bindId]

        post(url: url, body: body, token: token) { result in
            switch result {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let deviceToken = json["device_token"] as? String,
                      let recoveryKey = json["recovery_key"] as? String else {
                    completion(.failure(.parseError("Missing device_token or recovery_key")))
                    return
                }
                let dev = json["device"] as? [String: Any] ?? [:]
                completion(.success(AnfBindResult(
                    status: json["status"] as? String ?? "",
                    deviceToken: deviceToken,
                    recoveryKey: recoveryKey,
                    bindId: json["bind_id"] as? String ?? bindId,
                    deviceId: dev["id"] as? String ?? "",
                    serial: dev["serial"] as? String ?? serial
                )))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    public static func unbind(
        baseURL: String,
        serial: String,
        token: String,
        completion: @escaping (Result<Void, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/unbind"
        let body = ["serial": serial]

        post(url: url, body: body, token: token) { result in
            switch result {
            case .success: completion(.success(()))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public static func recover(
        baseURL: String,
        serial: String,
        recoveryKey: String,
        token: String,
        completion: @escaping (Result<AnfRecoverResult, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/recover"
        let body = ["serial": serial, "recovery_key": recoveryKey]

        post(url: url, body: body, token: token) { result in
            switch result {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let deviceToken = json["device_token"] as? String else {
                    completion(.failure(.parseError("Missing device_token")))
                    return
                }
                let dev = json["device"] as? [String: Any] ?? [:]
                let result = AnfRecoverResult(
                    deviceToken: deviceToken,
                    deviceId: dev["id"] as? String ?? "",
                    serial: dev["serial"] as? String ?? serial
                )
                completion(.success(result))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    public func session(
        service: String, firmwareVersion: String = "",
        completion: @escaping (Result<AnfDeviceSession, AnfDeviceError>) -> Void
    ) {
        let url = baseURL + "/api/v1/devices/sessions"
        var body = ["service": service]
        if !firmwareVersion.isEmpty { body["firmware_version"] = firmwareVersion }
        Self.post(url: url, body: body, token: token) { result in
            switch result {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let sessionToken = json["session_token"] as? String else {
                    completion(.failure(.parseError("Missing session_token")))
                    return
                }
                let sess = AnfDeviceSession(
                    sessionToken: sessionToken,
                    endpoint: json["endpoint"] as? String ?? "",
                    service: json["service"] as? String ?? service,
                    expiresAt: json["expires_at"] as? String ?? ""
                )
                completion(.success(sess))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    public func mediaStreamSession(
        rootID: String,
        completion: @escaping (Result<(wsURL: String, token: String), AnfDeviceError>) -> Void
    ) {
        session(service: "media") { result in
            switch result {
            case .success(let sess):
                var ws = sess.endpoint
                    .replacingOccurrences(of: "https://", with: "wss://")
                    .replacingOccurrences(of: "http://", with: "ws://")
                ws += "/v1/vault/ingest/\(rootID)"
                completion(.success((wsURL: ws, token: sess.sessionToken)))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    // MARK: - Devices

    public struct DeviceRoot {
        public let id: String
        public let rootId: String
        public let highWatermark: Int64
    }

    public func listDevices(
        completion: @escaping (Result<[DeviceRoot], AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                Self.get(url: "\(Self.cleanURL(baseURL))/api/v1/services/vault/devices", token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                        let arr = parsed["devices"] as? [[String: Any]] ?? []
                        let devices = arr.map { m in
                            DeviceRoot(
                                id: m["root_id"] as? String ?? "",
                                rootId: m["root_id"] as? String ?? "",
                                highWatermark: (m["watermark"] as? NSNumber)?.int64Value ?? 0
                            )
                        }
                        completion(.success(devices))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Media Entries

    public struct MediaEntry {
        public let lsn: Int64
        public let mediaType: String
        public let codec: String
        public let durationMs: Int64
        public let startTs: Int64
        public let endTs: Int64
        public let byteSize: Int64
    }

    public func listEntries(
        rootID: String,
        fromMs: Int64? = nil,
        toMs: Int64? = nil,
        limit: Int? = nil,
        afterLsn: Int64? = nil,
        lanes: String? = nil,
        completion: @escaping (Result<[MediaEntry], AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                var params: [String] = ["root_id=\(rootID)"]
                if let f = fromMs { params.append("from=\(f)") }
                if let t = toMs { params.append("to=\(t)") }
                if let l = limit { params.append("limit=\(l)") }
                if let a = afterLsn { params.append("after_lsn=\(a)") }
                if let ln = lanes { params.append("lanes=\(ln)") }
                let query = "?" + params.joined(separator: "&")
                let url = "\(Self.cleanURL(baseURL))/api/v1/services/vault/entries\(query)"
                Self.get(url: url, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                        let arr = envelope["entries"] as? [[String: Any]] ?? []
                        let entries = arr.map { m in
                            MediaEntry(
                                lsn: (m["lsn"] as? NSNumber)?.int64Value ?? 0,
                                mediaType: m["media_type"] as? String ?? "",
                                codec: m["codec"] as? String ?? "",
                                durationMs: (m["duration_ms"] as? NSNumber)?.int64Value ?? 0,
                                startTs: (m["start_ts"] as? NSNumber)?.int64Value ?? 0,
                                endTs: (m["end_ts"] as? NSNumber)?.int64Value ?? 0,
                                byteSize: (m["byte_size"] as? NSNumber)?.int64Value ?? 0
                            )
                        }
                        completion(.success(entries))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Recordings

    public struct MediaRecording {
        public let recordingId: String
        public let deviceId: String
        public let status: String
        public let startMs: Int64
        public let endMs: Int64
        public let durationMs: Int64
        public let entryCount: Int
        public let lsnStart: Int64
        public let lsnEnd: Int64
        public let lanes: [Int]
        public let playUrl: String
        public let thumbnailUrl: String

        public var mediaType: String {
            if lanes.contains(0) && lanes.contains(10) { return "all" }
            if lanes.contains(10) { return "video" }
            return "audio"
        }
    }

    public func listRecordings(
        rootID: String,
        status: String? = nil,
        limit: Int? = nil,
        completion: @escaping (Result<[MediaRecording], AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                var params: [String] = ["root_id=\(rootID)"]
                if let s = status { params.append("status=\(s)") }
                if let l = limit { params.append("limit=\(l)") }
                let query = "?" + params.joined(separator: "&")
                let url = "\(Self.cleanURL(baseURL))/api/v1/services/media/recordings\(query)"
                Self.get(url: url, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                        let arr = parsed["recordings"] as? [[String: Any]] ?? []
                        let recordings = arr.map { m in
                            MediaRecording(
                                recordingId: m["recording_id"] as? String ?? "",
                                deviceId: m["device_id"] as? String ?? "",
                                status: m["status"] as? String ?? "",
                                startMs: (m["start_ms"] as? NSNumber)?.int64Value ?? 0,
                                endMs: (m["end_ms"] as? NSNumber)?.int64Value ?? 0,
                                durationMs: (m["duration_ms"] as? NSNumber)?.int64Value ?? 0,
                                entryCount: (m["entry_count"] as? NSNumber)?.intValue ?? 0,
                                lsnStart: (m["lsn_start"] as? NSNumber)?.int64Value ?? 0,
                                lsnEnd: (m["lsn_end"] as? NSNumber)?.int64Value ?? 0,
                                lanes: m["lanes"] as? [Int] ?? [],
                                playUrl: m["play_url"] as? String ?? "",
                                thumbnailUrl: m["thumbnail_url"] as? String ?? ""
                            )
                        }
                        completion(.success(recordings))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public struct RecordingEvent {
        public let type: String
        public let recording: MediaRecording
    }

    public class RecordingStream {
        private var task: URLSessionDataTask?
        private var buffer = ""
        private var currentEvent = ""
        private var currentData = ""
        private let onEvent: (RecordingEvent) -> Void
        private let onError: (Error) -> Void

        init(url: URL, token: String, onEvent: @escaping (RecordingEvent) -> Void, onError: @escaping (Error) -> Void) {
            self.onEvent = onEvent
            self.onError = onError

            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            req.timeoutInterval = .infinity

            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = .infinity
            config.timeoutIntervalForResource = .infinity
            let session = URLSession(configuration: config, delegate: SSEDelegate(stream: self), delegateQueue: nil)
            task = session.dataTask(with: req)
            task?.resume()
        }

        public func stop() {
            task?.cancel()
            task = nil
        }

        fileprivate func processChunk(_ chunk: String) {
            buffer += chunk
            while let range = buffer.range(of: "\n") {
                let line = String(buffer[buffer.startIndex..<range.lowerBound])
                buffer = String(buffer[range.upperBound...])
                processLine(line)
            }
        }

        private func processLine(_ line: String) {
            if line.hasPrefix("event:") {
                currentEvent = line.replacingOccurrences(of: "event:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                currentData += line.replacingOccurrences(of: "data:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.isEmpty && !currentData.isEmpty {
                if let data = currentData.data(using: .utf8),
                   let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let rec = MediaRecording(
                        recordingId: m["recording_id"] as? String ?? "",
                        deviceId: m["device_id"] as? String ?? "",
                        status: m["status"] as? String ?? "",
                        startMs: (m["start_ms"] as? NSNumber)?.int64Value ?? 0,
                        endMs: (m["end_ms"] as? NSNumber)?.int64Value ?? 0,
                        durationMs: (m["duration_ms"] as? NSNumber)?.int64Value ?? 0,
                        entryCount: (m["entry_count"] as? NSNumber)?.intValue ?? 0,
                        lsnStart: (m["lsn_start"] as? NSNumber)?.int64Value ?? 0,
                        lsnEnd: (m["lsn_end"] as? NSNumber)?.int64Value ?? 0,
                        lanes: m["lanes"] as? [Int] ?? [],
                        playUrl: m["play_url"] as? String ?? "",
                        thumbnailUrl: m["thumbnail_url"] as? String ?? ""
                    )
                    onEvent(RecordingEvent(type: currentEvent, recording: rec))
                }
                currentEvent = ""
                currentData = ""
            }
        }

        fileprivate func handleError(_ error: Error) {
            onError(error)
        }

        private class SSEDelegate: NSObject, URLSessionDataDelegate {
            weak var stream: RecordingStream?
            init(stream: RecordingStream) { self.stream = stream }

            func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
                if let chunk = String(data: data, encoding: .utf8) {
                    stream?.processChunk(chunk)
                }
            }

            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                if let error = error, (error as NSError).code != NSURLErrorCancelled {
                    stream?.handleError(error)
                }
            }
        }
    }

    public func streamRecordings(
        deviceId: String,
        onEvent: @escaping (RecordingEvent) -> Void,
        onError: @escaping (Error) -> Void
    ) -> RecordingStream {
        let urlStr = "\(Self.cleanURL(baseURL))/api/v1/services/media/recordings/events?device=\(deviceId)"
        return RecordingStream(url: URL(string: urlStr)!, token: token, onEvent: onEvent, onError: onError)
    }

    // MARK: - Transcription

    public struct TranscribeResult {
        public let text: String
        public let language: String
        public let duration: Double
    }

    public func transcripts(
        rootID: String, fromMs: Int64, toMs: Int64,
        completion: @escaping (Result<[[String: Any]], AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                let url = "\(Self.cleanURL(baseURL))/api/v1/services/media/transcripts?root_id=\(rootID)&from=\(fromMs)&to=\(toMs)"
                Self.get(url: url, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                        let arr = envelope["transcripts"] as? [[String: Any]] ?? []
                        completion(.success(arr))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Transcribe (live STT)

    public func transcribe(
        providerID: String,
        audioData: Data,
        filename: String = "audio.wav",
        completion: @escaping (Result<TranscribeResult, AnfDeviceError>) -> Void
    ) {
        session(service: "transcribe") { [self] result in
            switch result {
            case .success(let sess):
                let boundary = UUID().uuidString
                var body = Data()
                body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"provider_id\"\r\n\r\n\(providerID)\r\n".data(using: .utf8)!)
                body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
                body.append(audioData)
                body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

                let url = sess.endpoint + "/api/v1/services/transcribe"
                guard let reqURL = URL(string: url) else {
                    completion(.failure(.parseError("Invalid URL")))
                    return
                }
                var req = URLRequest(url: reqURL)
                req.httpMethod = "POST"
                req.setValue("Bearer \(sess.sessionToken)", forHTTPHeaderField: "Authorization")
                req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
                req.httpBody = body

                URLSession.shared.dataTask(with: req) { data, response, error in
                    if let error = error { completion(.failure(.networkError(error))); return }
                    guard let http = response as? HTTPURLResponse, let data = data else {
                        completion(.failure(.parseError("No response"))); return
                    }
                    if http.statusCode >= 400 {
                        let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
                        completion(.failure(.httpError(statusCode: http.statusCode, message: msg))); return
                    }
                    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        completion(.failure(.parseError("Invalid transcribe response"))); return
                    }
                    completion(.success(TranscribeResult(
                        text: json["text"] as? String ?? "",
                        language: json["language"] as? String ?? "",
                        duration: (json["duration"] as? NSNumber)?.doubleValue ?? 0
                    )))
                }.resume()
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Invoke (LLM proxy)

    public struct InvokeResult {
        public let content: String
        public let model: String
        public let inputTokens: Int
        public let outputTokens: Int
    }

    public func invoke(
        providerID: String,
        model: String,
        messages: [[String: Any]],
        completion: @escaping (Result<InvokeResult, AnfDeviceError>) -> Void
    ) {
        session(service: "invoke") { [self] result in
            switch result {
            case .success(let sess):
                let url = sess.endpoint + "/api/v1/services/invoke"
                let body: [String: Any] = [
                    "provider_id": providerID,
                    "model": model,
                    "messages": messages
                ]
                Self.postAny(url: url, body: body, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            completion(.failure(.parseError("Invalid invoke response"))); return
                        }
                        completion(.success(InvokeResult(
                            content: json["content"] as? String ?? "",
                            model: json["model"] as? String ?? "",
                            inputTokens: (json["input_tokens"] as? NSNumber)?.intValue ?? 0,
                            outputTokens: (json["output_tokens"] as? NSNumber)?.intValue ?? 0
                        )))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Export

    public struct ExportTask {
        public let id: String
        public let status: String
        public let downloadURL: String
        public let error: String
    }

    public func exportCreate(
        rootID: String, fromMs: Int64, toMs: Int64, format: String = "mp4",
        completion: @escaping (Result<ExportTask, AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                let url = "\(sess.endpoint)/v1/media/\(rootID)/export"
                let body: [String: Any] = ["from_ms": fromMs, "to_ms": toMs, "format": format]
                Self.postAny(url: url, body: body, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            completion(.failure(.parseError("Invalid export response"))); return
                        }
                        completion(.success(Self.parseExportTask(json)))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public func exportStatus(
        rootID: String, taskID: String,
        completion: @escaping (Result<ExportTask, AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                let url = "\(sess.endpoint)/v1/media/\(rootID)/export/\(taskID)"
                Self.get(url: url, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            completion(.failure(.parseError("Invalid export status response"))); return
                        }
                        completion(.success(Self.parseExportTask(json)))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    private static func parseExportTask(_ json: [String: Any]) -> ExportTask {
        ExportTask(
            id: json["id"] as? String ?? "",
            status: json["status"] as? String ?? "",
            downloadURL: json["download_url"] as? String ?? "",
            error: json["error"] as? String ?? ""
        )
    }

    // MARK: - Playback

    public func hlsPlaylistURL(
        rootID: String, fromMs: Int64, toMs: Int64,
        completion: @escaping (Result<String, AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                let url = "\(Self.cleanURL(baseURL))/api/v1/services/media/hls/playlist?root_id=\(rootID)&from=\(fromMs)&to=\(toMs)&token=\(sess.sessionToken)"
                completion(.success(url))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    // MARK: - Share

    public struct ShareResult {
        public let id: String
        public let shareURL: String
        public let expiresAt: String
    }

    public func createShare(
        rootID: String,
        scope: String = "full",
        fromMs: Int64 = 0, toMs: Int64 = 0,
        expiresIn: Int = 86400,
        completion: @escaping (Result<ShareResult, AnfDeviceError>) -> Void
    ) {
        session(service: "media") { [self] result in
            switch result {
            case .success(let sess):
                let url = "\(Self.cleanURL(baseURL))/api/v1/services/vault/shares?root_id=\(rootID)"
                var body: [String: Any] = ["scope": scope, "expires_in": expiresIn]
                if fromMs > 0 { body["from_ms"] = fromMs }
                if toMs > 0 { body["to_ms"] = toMs }
                Self.postAny(url: url, body: body, token: sess.sessionToken) { res in
                    switch res {
                    case .success(let data):
                        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            completion(.failure(.parseError("Invalid share response")))
                            return
                        }
                        completion(.success(ShareResult(
                            id: json["id"] as? String ?? "",
                            shareURL: json["share_url"] as? String ?? "",
                            expiresAt: json["expires_at"] as? String ?? ""
                        )))
                    case .failure(let err): completion(.failure(err))
                    }
                }
            case .failure(let err): completion(.failure(err))
            }
        }
    }


    // MARK: - Firmware OTA

    public struct FirmwareInfo {
        public let id: String
        public let version: String
        public let channel: String
        public let hash: String
        public let size: Int64
        public let releaseNotes: String
        public let downloadURL: String
    }

    public struct FirmwareCheckResult {
        public let upToDate: Bool
        public let currentVersion: String
        public let available: FirmwareInfo?
        public let updateBlocked: Bool
        public let blockedReasons: [String]
        public let blockedVersion: String
        public let compatibility: [String: String]
    }

    public struct FirmwareListResult {
        public let currentVersion: String
        public let firmware: [FirmwareInfo]
    }

    public func checkFirmware(
        currentVersion: String,
        completion: @escaping (Result<FirmwareCheckResult, AnfDeviceError>) -> Void
    ) {
        let url = Self.cleanURL(baseURL) + "/api/v1/devices/firmware/check"
        let body: [String: String] = ["firmware_version": currentVersion]
        Self.post(url: url, body: body, token: token) { res in
            switch res {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(.parseError("Invalid firmware check response")))
                    return
                }
                var available: FirmwareInfo?
                if let av = json["available"] as? [String: Any] {
                    available = Self.parseFirmwareInfo(av)
                }
                var compat: [String: String] = [:]
                if let c = json["compatibility"] as? [String: Any] {
                    for (k, v) in c { compat[k] = "\(v)" }
                }
                completion(.success(FirmwareCheckResult(
                    upToDate: json["up_to_date"] as? Bool ?? true,
                    currentVersion: json["current_version"] as? String ?? "",
                    available: available,
                    updateBlocked: json["update_blocked"] as? Bool ?? false,
                    blockedReasons: json["blocked_reasons"] as? [String] ?? [],
                    blockedVersion: json["blocked_version"] as? String ?? "",
                    compatibility: compat
                )))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public func listFirmware(
        completion: @escaping (Result<FirmwareListResult, AnfDeviceError>) -> Void
    ) {
        let url = Self.cleanURL(baseURL) + "/api/v1/devices/firmware"
        Self.get(url: url, token: token) { res in
            switch res {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(.parseError("Invalid firmware list response")))
                    return
                }
                let items = (json["firmware"] as? [[String: Any]] ?? []).map { Self.parseFirmwareInfo($0) }
                completion(.success(FirmwareListResult(
                    currentVersion: json["current_version"] as? String ?? "",
                    firmware: items
                )))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public func downloadFirmwareURL(firmwareID: String) -> String {
        return Self.cleanURL(baseURL) + "/api/v1/devices/firmware/\(firmwareID)/download"
    }

    public func downloadDeviceFirmwareURL(firmwareID: String, completion: @escaping (Result<String, AnfDeviceError>) -> Void) {
        let url = Self.cleanURL(baseURL) + "/api/v1/devices/firmware/\(firmwareID)/download?token=\(token)"
        completion(.success(url))
    }

    public func downloadDeviceFirmware(
        firmwareID: String,
        completion: @escaping (Result<Data, AnfDeviceError>) -> Void
    ) {
        let url = Self.cleanURL(baseURL) + "/api/v1/devices/firmware/\(firmwareID)/download"
        Self.get(url: url, token: token) { res in
            switch res {
            case .success(let data): completion(.success(data))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    public func reportFirmwareUpdate(
        firmwareVersionID: String, status: String, errorMessage: String = "",
        completion: @escaping (Result<Void, AnfDeviceError>) -> Void
    ) {
        let url = Self.cleanURL(baseURL) + "/api/v1/devices/firmware/report"
        let body: [String: Any] = [
            "firmware_version_id": firmwareVersionID,
            "status": status,
            "error_message": errorMessage
        ]
        Self.postAny(url: url, body: body, token: token) { res in
            switch res {
            case .success: completion(.success(()))
            case .failure(let err): completion(.failure(err))
            }
        }
    }

    private static func parseFirmwareInfo(_ json: [String: Any]) -> FirmwareInfo {
        FirmwareInfo(
            id: json["id"] as? String ?? "",
            version: json["version"] as? String ?? "",
            channel: json["channel"] as? String ?? "",
            hash: json["hash"] as? String ?? "",
            size: (json["size"] as? NSNumber)?.int64Value ?? 0,
            releaseNotes: json["release_notes"] as? String ?? "",
            downloadURL: json["download_url"] as? String ?? ""
        )
    }

    // MARK: - Private helpers

    private static func cleanURL(_ url: String) -> String {
        var u = url
        while u.hasSuffix("/") { u = String(u.dropLast()) }
        return u
    }

    private static func post(
        url: String,
        body: [String: String],
        token: String?,
        completion: @escaping (Result<Data, AnfDeviceError>) -> Void
    ) {
        guard let reqURL = URL(string: url) else {
            completion(.failure(.parseError("Invalid URL")))
            return
        }

        var req = URLRequest(url: reqURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let t = token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(.networkError(error)))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(.parseError("No response")))
                return
            }
            if http.statusCode == 409 {
                completion(.failure(.alreadyActivated))
                return
            }
            if http.statusCode >= 400 {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
                completion(.failure(.httpError(statusCode: http.statusCode, message: msg)))
                return
            }
            completion(.success(data))
        }.resume()
    }

    private static func get(
        url: String,
        token: String,
        completion: @escaping (Result<Data, AnfDeviceError>) -> Void
    ) {
        guard let reqURL = URL(string: url) else {
            completion(.failure(.parseError("Invalid URL")))
            return
        }
        var req = URLRequest(url: reqURL)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(.networkError(error)))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(.parseError("No response")))
                return
            }
            if http.statusCode >= 400 {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
                completion(.failure(.httpError(statusCode: http.statusCode, message: msg)))
                return
            }
            completion(.success(data))
        }.resume()
    }

    private static func postAny(
        url: String,
        body: [String: Any],
        token: String,
        completion: @escaping (Result<Data, AnfDeviceError>) -> Void
    ) {
        guard let reqURL = URL(string: url) else {
            completion(.failure(.parseError("Invalid URL")))
            return
        }
        var req = URLRequest(url: reqURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(.networkError(error)))
                return
            }
            guard let http = response as? HTTPURLResponse, let data = data else {
                completion(.failure(.parseError("No response")))
                return
            }
            if http.statusCode >= 400 {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String ?? ""
                completion(.failure(.httpError(statusCode: http.statusCode, message: msg)))
                return
            }
            completion(.success(data))
        }.resume()
    }
}
