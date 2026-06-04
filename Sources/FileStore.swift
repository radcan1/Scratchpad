import Foundation

struct FileStore {
    private let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private func url(for note: Int) -> URL {
        docs.appendingPathComponent("Scratchpad\(note).md")
    }

    func load(note: Int) -> String {
        (try? String(contentsOf: url(for: note), encoding: .utf8)) ?? ""
    }

    func save(_ text: String, note: Int) {
        try? text.write(to: url(for: note), atomically: true, encoding: .utf8)
    }
}
