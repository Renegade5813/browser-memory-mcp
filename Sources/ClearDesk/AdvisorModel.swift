import Foundation

enum AdvisorModel: Sendable {
    case apple, gemma

    var name: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .gemma: "Gemma 4 via Ollama"
        }
    }

    var unavailable: String? {
        self == .apple ? advisorUnavailable() : nil
    }
}

enum LocalOllama {
    private static let model = "gemma4:latest"
    private static let base = URL(string: "http://127.0.0.1:11434/api/")!
    private static let session = URLSession(configuration: .ephemeral, delegate: LoopbackOnly(), delegateQueue: nil)

    // The local process can return errors, but it cannot redirect file context off-device.
    private final class LoopbackOnly: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func hasGemma() async -> Bool {
        struct Catalog: Decodable {
            struct Model: Decodable { let name: String; let size: Int64 }
            let models: [Model]
        }
        let request = URLRequest(url: base.appendingPathComponent("tags"), timeoutInterval: 2)
        guard let data = try? await fetch(request), let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else {
            return false
        }
        return catalog.models.contains { $0.name == model && $0.size > 0 }
    }

    @MainActor static func respond(instructions: String, prompt: String, maxTokens: Int,
                        schema: [String: Any]? = nil) async throws -> String {
        struct Reply: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        var body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": prompt]],
            "stream": false,
            "think": false,
            "options": ["num_ctx": 4096, "num_predict": maxTokens, "temperature": 0.2]
        ]
        if let schema { body["format"] = schema }
        var request = URLRequest(url: base.appendingPathComponent("chat"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let reply = try JSONDecoder().decode(Reply.self, from: await fetch(request))
        let content = reply.message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw URLError(.cannotDecodeContentData) }
        return content
    }

    private static func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
