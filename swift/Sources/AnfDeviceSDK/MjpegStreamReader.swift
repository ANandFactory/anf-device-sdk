import Foundation
#if canImport(UIKit)
import UIKit
#endif

public final class MjpegStreamReader {

    private var task: URLSessionDataTask?
    private var currentUrl: String?
    private let queue = DispatchQueue(label: "com.anandfactory.anfsdk.mjpeg", qos: .userInitiated)

    public var onFrame: ((Data) -> Void)?
    public var onConnectionFailed: (() -> Void)?
    public private(set) var fps: Float = 0

    public init() {}

    public func start(url: String) {
        guard url != currentUrl else { return }
        stop()
        currentUrl = url
        queue.async { [weak self] in self?.connectLoop(url: url) }
    }

    public func stop() {
        currentUrl = nil
        task?.cancel()
        task = nil
        fps = 0
    }

    private func connectLoop(url: String) {
        while currentUrl == url {
            guard let parsed = URL(string: url) else { return }
            let host = parsed.host ?? "192.168.1.11"
            let port = parsed.port ?? 81
            let path = parsed.path.isEmpty ? "/stream" : parsed.path

            var inputStream: InputStream?
            var outputStream: OutputStream?
            Stream.getStreamsToHost(
                withName: host, port: port,
                inputStream: &inputStream, outputStream: &outputStream
            )

            guard let ins = inputStream, let outs = outputStream else {
                onConnectionFailed?()
                Thread.sleep(forTimeInterval: 2)
                continue
            }

            ins.open()
            outs.open()

            let req = "GET \(path) HTTP/1.0\r\nHost: \(host)\r\n\r\n"
            let reqData = Array(req.utf8)
            outs.write(reqData, maxLength: reqData.count)

            skipHttpHeaders(ins)

            var frameCount = 0
            var lastFpsTime = Date()
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 65536)
            defer { buf.deallocate() }

            while currentUrl == url {
                guard readUntilBoundary(ins) else { break }
                guard let len = readJpegFrame(ins, buf: buf, bufSize: 65536) else { break }
                if len > 0 {
                    let data = Data(bytes: buf, count: len)
                    onFrame?(data)
                    frameCount += 1
                    let now = Date()
                    let elapsed = now.timeIntervalSince(lastFpsTime)
                    if elapsed >= 1.0 {
                        fps = Float(frameCount) / Float(elapsed)
                        frameCount = 0
                        lastFpsTime = now
                    }
                }
            }

            let gotFrames = frameCount > 0
            ins.close()
            outs.close()

            if currentUrl == url {
                if !gotFrames { onConnectionFailed?() }
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }

    private func skipHttpHeaders(_ stream: InputStream) {
        var cr = 0
        var byte: UInt8 = 0
        while stream.hasBytesAvailable {
            let n = stream.read(&byte, maxLength: 1)
            if n <= 0 { return }
            if byte == 0x0D {
                cr += 1
            } else if byte == 0x0A && cr >= 1 {
                cr += 1
                if cr >= 4 { return }
            } else {
                cr = 0
            }
        }
    }

    private func readUntilBoundary(_ stream: InputStream) -> Bool {
        let marker: [UInt8] = Array("--frame\r\n".utf8)
        var matched = 0
        var byte: UInt8 = 0
        while stream.hasBytesAvailable {
            let n = stream.read(&byte, maxLength: 1)
            if n <= 0 { return false }
            if byte == marker[matched] {
                matched += 1
                if matched == marker.count { return true }
            } else {
                matched = 0
            }
        }
        return false
    }

    private func readJpegFrame(_ stream: InputStream, buf: UnsafeMutablePointer<UInt8>, bufSize: Int) -> Int? {
        var contentLength = -1
        while true {
            guard let line = readLine(stream) else { return nil }
            if line.isEmpty { break }
            if line.lowercased().hasPrefix("content-length:") {
                let val = line.dropFirst("Content-Length:".count).trimmingCharacters(in: .whitespaces)
                contentLength = Int(val) ?? -1
            }
        }
        guard contentLength > 0, contentLength <= bufSize else { return nil }

        var totalRead = 0
        while totalRead < contentLength {
            let n = stream.read(buf + totalRead, maxLength: contentLength - totalRead)
            if n <= 0 { return nil }
            totalRead += n
        }
        return contentLength
    }

    private func readLine(_ stream: InputStream) -> String? {
        var result: [UInt8] = []
        var byte: UInt8 = 0
        while stream.hasBytesAvailable {
            let n = stream.read(&byte, maxLength: 1)
            if n <= 0 { return nil }
            if byte == 0x0A {
                if result.last == 0x0D { result.removeLast() }
                return String(bytes: result, encoding: .utf8)
            }
            result.append(byte)
        }
        return nil
    }
}
