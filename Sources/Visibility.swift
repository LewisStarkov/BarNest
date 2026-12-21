import Foundation
import CoreFoundation

struct VisibilityEntry: Identifiable, Equatable {
    let id: String
    let allowed: Bool
}

enum VisibilityError: LocalizedError {
    case permission, format, duplicate(String), write, verification, recovery

    var errorDescription: String? {
        switch self {
        case .permission: return "Menu bar access is required. Grant access in BarNest Settings."
        case .format: return "This menu bar preference format is unsupported."
        case .duplicate(let id): return "The menu bar preferences contain duplicate entries for \(id)."
        case .write: return "macOS could not save the menu bar preferences."
        case .verification: return "Menu bar preferences changed during the update. Try again or restore the icons."
        case .recovery: return "The recovery file could not be saved or read. Hiding is paused."
        }
    }
}

/// The operating system stores a binary plist of alternating location and application records.
/// Preserve unknown locations and fields verbatim in the data model.
struct VisibilityDocument {
    private var records: [Any]
    private var indexes: [String: Int] = [:]

    init(data: Data) throws {
        guard let records = try PropertyListSerialization.propertyList(from: data, format: nil) as? [Any],
              records.count.isMultiple(of: 2) else { throw VisibilityError.format }
        self.records = records
        for index in stride(from: 0, to: records.count, by: 2) {
            guard let key = records[index] as? [String: Any],
                  let bundle = key["bundle"] as? [String: Any],
                  let id = bundle["_0"] as? String, !id.isEmpty,
                  let value = records[index + 1] as? [String: Any],
                  let flag = value["isAllowed"] as? NSNumber,
                  CFGetTypeID(flag) == CFBooleanGetTypeID() else { continue }
            guard indexes[id] == nil else { throw VisibilityError.duplicate(id) }
            indexes[id] = index + 1
        }
        if !records.isEmpty && indexes.isEmpty { throw VisibilityError.format }
    }

    var entries: [VisibilityEntry] {
        indexes.compactMap { id, index in
            guard let record = records[index] as? [String: Any], let flag = record["isAllowed"] as? Bool else { return nil }
            return VisibilityEntry(id: id, allowed: flag)
        }
    }

    func allowed(_ id: String) -> Bool? {
        guard let index = indexes[id], let record = records[index] as? [String: Any] else { return nil }
        return record["isAllowed"] as? Bool
    }

    @discardableResult mutating func setAllowed(_ newValue: Bool, for id: String) -> Bool {
        guard let index = indexes[id], var record = records[index] as? [String: Any],
              let old = record["isAllowed"] as? Bool, old != newValue else { return false }
        record["isAllowed"] = newValue
        records[index] = record
        return true
    }

    func encoded() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
    }
}

protocol VisibilityStorage {
    func read() throws -> VisibilityDocument
    func write(_ document: VisibilityDocument) throws
}

protocol RecoveryStorage {
    func load() throws -> Set<String>
    func save(_ ids: Set<String>) throws
}

/// A write-ahead record of switches BarNest itself turned off. An atomic local write
/// completes before the corresponding system change is attempted.
struct RecoveryFile: RecoveryStorage {
    let url: URL

    func load() throws -> Set<String> {
        if !FileManager.default.fileExists(atPath: url.path) { return [] }
        do { return try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: url)) }
        catch { throw VisibilityError.recovery }
    }

    func save(_ ids: Set<String>) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(ids.sorted()).write(to: url, options: .atomic)
        } catch { throw VisibilityError.recovery }
    }
}

/// Reconciles only registered, selected third-party apps. Never turns on an app that
/// the user had switched off before BarNest took ownership of its switch.
final class VisibilityController {
    private let storage: VisibilityStorage
    private let recovery: RecoveryStorage
    private let ownID: String

    init(storage: VisibilityStorage, recovery: RecoveryStorage, ownID: String) {
        self.storage = storage
        self.recovery = recovery
        self.ownID = ownID
    }

    func canManage(_ id: String) -> Bool {
        id != ownID && !id.lowercased().hasPrefix("com.apple.")
    }

    func snapshot() throws -> (entries: [VisibilityEntry], owned: Set<String>) {
        (try storage.read().entries, try recovery.load())
    }

    @discardableResult func apply(hiding requested: Set<String>) throws -> Set<String> {
        let desired = Set(requested.filter(canManage))
        let previous = try recovery.load()
        let original = try storage.read()
        var owned = previous
        for id in desired where original.allowed(id) == true { owned.insert(id) }
        // Persist any new ownership before touching the operating system.
        if owned != previous { try recovery.save(owned) }

        // Re-read immediately before updating to preserve records added by macOS meanwhile.
        var document = try storage.read()
        let newOwnership = desired.filter { document.allowed($0) == true && !owned.contains($0) }
        if !newOwnership.isEmpty {
            owned.formUnion(newOwnership)
            try recovery.save(owned)
            document = try storage.read()
        }
        var expected: [String: Bool] = [:]
        var changed = false
        for id in owned where canManage(id) {
            guard let existing = document.allowed(id) else { continue }
            let target = !desired.contains(id)
            expected[id] = target
            if existing != target { changed = document.setAllowed(target, for: id) || changed }
        }
        if changed { try storage.write(document) }
        let verified = try storage.read()
        guard expected.allSatisfy({ verified.allowed($0.key) == $0.value }) else {
            throw VisibilityError.verification
        }
        let remaining = owned.intersection(desired).filter { verified.allowed($0) == false }
        if owned != remaining { try recovery.save(remaining) }
        return remaining
    }

    func restore() throws {
        if try recovery.load().isEmpty { return }
        try apply(hiding: [])
    }
}
