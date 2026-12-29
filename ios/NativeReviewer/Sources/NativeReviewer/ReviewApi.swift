#if canImport(UIKit) && DEBUG
import Foundation
import NativeReviewerCore
import UIKit

struct ReviewFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// The routes of the server on this computer, the same ones the bar of react-reviewer has.
struct ReviewApi: Sendable {
    private let origin: String
    private let session: URLSession

    init(port: Int) {
        origin = "http://localhost:\(port)"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    private struct Refusal: Decodable { var message: String }
    private struct Nothing: Decodable {}
    private struct Creation: Encodable { var mark: NewMark; var screenshots: Screenshots }
    private struct Created: Decodable { var mark: Mark }
    private struct CaseText: Encodable { var path, text: String }

    private func url(_ parts: [String], query: [String: String] = [:]) -> URL {
        var url = URL(string: "\(origin)/@native-reviewer")!
        for part in parts { url.append(path: part) }
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        return url
    }

    private func ask<Answer: Decodable>(_ parts: [String], query: [String: String] = [:], method: String = "GET", body: Data? = nil) async throws -> Answer {
        var request = URLRequest(url: url(parts, query: query))
        request.httpMethod = method
        if method != "GET" {
            // The server refuses a write that does not say where it comes from.
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body ?? Data("{}".utf8)
        }
        let answer: (data: Data, response: URLResponse)
        do {
            answer = try await session.data(for: request)
        } catch {
            throw ReviewFailure(message: "The review server did not answer. Try again.")
        }
        let status = (answer.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            let refusal = try? JSONDecoder().decode(Refusal.self, from: answer.data)
            throw ReviewFailure(message: refusal?.message ?? "The server refused the request (\(status)).")
        }
        return try JSONDecoder().decode(Answer.self, from: answer.data)
    }

    func page(app: String, path: String) async throws -> PageState { try await ask(["page"], query: ["app": app, "path": path]) }
    func rounds() async throws -> ReviewState { try await ask(["rounds"]) }
    func cases(app: String, path: String) async throws -> CasesState { try await ask(["cases"], query: ["app": app, "path": path]) }

    func create(_ mark: NewMark, _ screenshots: Screenshots) async throws -> Mark {
        let body = try JSONEncoder().encode(Creation(mark: mark, screenshots: screenshots))
        let created: Created = try await ask(["marks"], method: "POST", body: body)
        return created.mark
    }

    func change(round: String, id: String, _ change: MarkChange) async throws {
        let _: Nothing = try await ask(["marks", round, id], method: "PATCH", body: JSONEncoder().encode(change))
    }

    func remove(round: String, id: String) async throws { let _: Nothing = try await ask(["marks", round, id], method: "DELETE") }
    func finish() async throws { let _: Nothing = try await ask(["finish"], method: "POST") }

    func answer(file: String, id: String, _ answer: CaseAnswer) async throws {
        let _: Nothing = try await ask(["cases", file, id], method: "PATCH", body: JSONEncoder().encode(answer))
    }

    func addCase(file: String, path: String, text: String) async throws {
        let _: Nothing = try await ask(["cases", file], method: "POST", body: JSONEncoder().encode(CaseText(path: path, text: text)))
    }

    func removeCase(file: String, id: String) async throws { let _: Nothing = try await ask(["cases", file, id], method: "DELETE") }

    func screenshot(round: String, name: String) async throws -> UIImage? {
        let answer = try await session.data(from: url(["files", round, name]))
        return UIImage(data: answer.0)
    }
}
#endif
