import Foundation
import XBotCore

final class EventStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    var onEvent: ((String, [String: Any]) -> Void)?
    var onDisconnect: (() -> Void)?

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var buffer = Data()
    private var closed = false
    private let lock = NSLock()

    func start(endpoint: OpenCodeEndpoint) {
        stop()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 0
        config.timeoutIntervalForResource = 0
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let nextSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        var request = URLRequest(url: endpoint.url.appending(path: "api/event"))
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let nextTask = nextSession.dataTask(with: request)
        lock.lock()
        closed = false
        buffer.removeAll()
        session = nextSession
        task = nextTask
        lock.unlock()
        nextTask.resume()
    }

    func stop() {
        lock.lock()
        closed = true
        buffer.removeAll()
        let oldTask = task
        let oldSession = session
        task = nil
        session = nil
        lock.unlock()
        oldTask?.cancel()
        oldSession?.invalidateAndCancel()
    }

    func urlSession(_ urlSession: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var chunks: [Data] = []
        lock.lock()
        guard urlSession === session, !closed else {
            lock.unlock()
            return
        }
        buffer.append(data)
        while let range = firstEventBoundary(in: buffer) {
            chunks.append(buffer.subdata(in: buffer.startIndex ..< range.lowerBound))
            buffer.removeSubrange(buffer.startIndex ..< range.upperBound)
        }
        lock.unlock()
        for chunk in chunks {
            handle(chunk)
        }
    }

    func urlSession(_ urlSession: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let shouldNotify = !closed && urlSession === session
        lock.unlock()
        guard shouldNotify else { return }
        onDisconnect?()
    }

    private func firstEventBoundary(in buffer: Data) -> Range<Data.Index>? {
        let crlf = Data("\r\n\r\n".utf8)
        let lf = Data("\n\n".utf8)
        let crlfRange = buffer.range(of: crlf)
        let lfRange = buffer.range(of: lf)
        switch (crlfRange, lfRange) {
        case let (crlf?, lf?):
            return crlf.lowerBound <= lf.lowerBound ? crlf : lf
        case let (crlf?, nil):
            return crlf
        case let (nil, lf?):
            return lf
        case (nil, nil):
            return nil
        }
    }

    private func handle(_ chunk: Data) {
        guard let text = String(data: chunk, encoding: .utf8) else { return }
        let payload = text
            .split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("data:") }
            .map { $0.dropFirst(5).trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
        guard let jsonData = payload.data(using: .utf8),
              let object = JSONValue.object(jsonData),
              let type = JSONValue.string(object, "type") else { return }
        let data = object["data"] as? [String: Any] ?? [:]
        onEvent?(type, data)
    }
}
