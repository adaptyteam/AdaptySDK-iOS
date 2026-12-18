//
//  ExchangeLog.swift
//  AdaptyRecipes-SwiftUI
//
//  Everything that the flow and the app tell each other, for the "Data exchange" screen.
//

import Foundation

struct ExchangeEntry: Identifiable, Sendable {
    enum Kind: Sendable {
        case fromFlow
        case toFlow
        case note
        case problem
    }

    let id = UUID()
    let date = Date()
    let kind: Kind
    let name: String
    let values: String?
}

@MainActor
final class ExchangeLog: ObservableObject {
    /// Newest first.
    @Published private(set) var entries: [ExchangeEntry] = []

    private let limit = 100
    /// Each entry also goes to the Xcode console.
    private let console: @MainActor (String) -> Void

    init(console: @escaping @MainActor (String) -> Void = { print($0) }) {
        self.console = console
    }

    /// `coalesce` replaces the newest entry when it has the same kind and name, so a value that changes
    /// many times in a row, like a picker's, takes one line.
    func add(_ kind: ExchangeEntry.Kind, _ name: String, _ values: [String: any Sendable]? = nil, coalesce: Bool = false) {
        let text = values.flatMap { values in
            values.isEmpty ? nil : values
                .sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value)" }
                .joined(separator: "\n")
        }
        let entry = ExchangeEntry(kind: kind, name: name, values: text)
        if coalesce, let newest = entries.first, newest.kind == kind, newest.name == name {
            entries[0] = entry
        } else {
            insert(entry)
        }
        // A merged entry goes to the console too, so the console shows the same last value as Data exchange.
        write(entry)
    }

    func problem(_ name: String, _ message: String) {
        let entry = ExchangeEntry(kind: .problem, name: name, values: message)
        insert(entry)
        write(entry)
    }

    private func insert(_ entry: ExchangeEntry) {
        entries.insert(entry, at: 0)
        entries.removeLast(max(0, entries.count - limit))
    }

    private func write(_ entry: ExchangeEntry) {
        console("[Exchange] \(entry.kind) \(entry.name) \(entry.values ?? "")")
    }
}
