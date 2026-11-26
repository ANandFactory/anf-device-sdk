import Foundation

public struct AnfActivateResult {
    public let deviceToken: String
    public let recoveryKey: String
    public let deviceId: String
    public let serial: String
    public let productId: String
    public let status: String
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
        completion: @escaping (Result<AnfActivateResult, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/activate"
        var body: [String: String] = ["serial": serial]
        if !activationCode.isEmpty { body["activation_code"] = activationCode }

        post(url: url, body: body, token: nil) { result in
            switch result {
            case .success(let data):
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let deviceToken = json["device_token"] as? String,
                      let recoveryKey = json["recovery_key"] as? String else {
                    completion(.failure(.parseError("Missing device_token or recovery_key")))
                    return
                }
                let dev = json["device"] as? [String: Any] ?? [:]
                let result = AnfActivateResult(
                    deviceToken: deviceToken,
                    recoveryKey: recoveryKey,
                    deviceId: dev["id"] as? String ?? "",
                    serial: dev["serial"] as? String ?? serial,
                    productId: dev["product_id"] as? String ?? "",
                    status: dev["status"] as? String ?? ""
                )
                completion(.success(result))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    public static func recover(
        baseURL: String,
        serial: String,
        recoveryKey: String,
        completion: @escaping (Result<AnfRecoverResult, AnfDeviceError>) -> Void
    ) {
        let url = cleanURL(baseURL) + "/api/v1/devices/recover"
        let body = ["serial": serial, "recovery_key": recoveryKey]

        post(url: url, body: body, token: nil) { result in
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
        service: String,
        completion: @escaping (Result<AnfDeviceSession, AnfDeviceError>) -> Void
    ) {
        let url = baseURL + "/api/v1/devices/sessions"
        Self.post(url: url, body: ["service": service], token: token) { result in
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
        completion: @escaping (Result<(wsURL: String, token: String), AnfDeviceError>) -> Void
    ) {
        session(service: "media") { result in
            switch result {
            case .success(let sess):
                var ws = sess.endpoint
                    .replacingOccurrences(of: "https://", with: "wss://")
                    .replacingOccurrences(of: "http://", with: "ws://")
                ws += "/stream"
                completion(.success((wsURL: ws, token: sess.sessionToken)))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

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
}
