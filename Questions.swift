import Foundation

// Requests belong to the running CLI process. Never serialize answers into projects.json.
struct CLIQuestion: Identifiable {
    let id = UUID()
    let key: String
    let title: String
    let options: [(label: String, detail: String)]
    let secret: Bool
    let acceptsText: Bool

    init?(_ input: Object) {
        guard let key = input["id"] as? String, let title = input["question"] as? String else { return nil }
        self.key = key
        self.title = title
        secret = input["isSecret"] as? Bool == true
        options = (input["options"] as? [Object] ?? []).compactMap { item in
            guard let label = item["label"] as? String else { return nil }
            return (label, item["description"] as? String ?? "")
        }
        acceptsText = options.isEmpty || secret || input["isOther"] as? Bool == true
    }
}

final class CLIQuestions {
    let requestID: AnyHashable
    var remaining: [CLIQuestion]
    var answers: [String: [String: [String]]] = [:]
    let reply: (Object) -> Void

    init(requestID: AnyHashable, questions: [CLIQuestion], reply: @escaping (Object) -> Void) {
        self.requestID = requestID
        self.remaining = questions
        self.reply = reply
    }
}

extension Conversation {
    func ask(_ params: Object, id: AnyHashable, reply: @escaping (Object) -> Void) {
        let questions = (params["questions"] as? [Object] ?? []).compactMap(CLIQuestion.init)
        guard !questions.isEmpty else { reply(["answers": Object()]); return }
        requests.append(CLIQuestions(requestID: id, questions: questions, reply: reply))
        question = requests.first?.remaining.first
    }

    func answer(_ item: CLIQuestion, text: String?) {
        guard let request = requests.first, request.remaining.first?.id == item.id else { return }
        request.answers[item.key] = ["answers": text.map { [$0] } ?? []]
        request.remaining.removeFirst()
        if request.remaining.isEmpty {
            requests.removeFirst()
            request.reply(["answers": request.answers])
        }
        question = requests.first?.remaining.first
    }

    func clearQuestions(_ id: AnyHashable? = nil) {
        requests.removeAll { id == nil || $0.requestID == id }
        question = requests.first?.remaining.first
    }
}

// Pending approvals are scoped to a live conversation and never saved to disk.
struct CLIApproval: Identifiable {
    let id = UUID()
    let requestID: AnyHashable
    let project: String
    let title: String
    let details: String
    let allowTitle: String
    let reply: (Bool) -> Void
}
