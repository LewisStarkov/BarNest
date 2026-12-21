import Foundation

func record(_ id: String, allowed: Bool) -> [Any] {
    let key = ["bundle": ["_0": id]]
    return [key, ["location": key, "isAllowed": allowed, "unknownField": "preserve-me"]]
}
func document(_ records: [Any]) throws -> VisibilityDocument {
    try VisibilityDocument(data: PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0))
}
final class FakeStorage: VisibilityStorage {
    var current: VisibilityDocument
    var fail = false
    var writeThenFail = false
    var ignoreWrite = false
    var writes = 0
    init(_ current: VisibilityDocument) { self.current = current }
    func read() throws -> VisibilityDocument { current }
    func write(_ document: VisibilityDocument) throws {
        writes += 1
        if fail { throw VisibilityError.write }
        if !ignoreWrite { current = document }
        if writeThenFail { throw VisibilityError.write }
    }
}
struct Failure: Error {}
func check(_ condition: Bool, _ message: String) throws {
    guard condition else { print("FAIL: \(message)"); throw Failure() }
    print("PASS: \(message)")
}
func run() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BarNestTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let journal = RecoveryFile(url: directory.appendingPathComponent("recovery.json"))
    let original = record("com.example.alpha", allowed: true)
        + record("com.example.beta", allowed: false)
        + record("com.apple.controlcenter", allowed: true)
        + record("local.barnest.app", allowed: true)
        + [["adhocBinary": ["_0": "other"]], ["isAllowed": true, "custom": "value"]]
    let storage = FakeStorage(try document(original))
    let controller = VisibilityController(storage: storage, recovery: journal, ownID: "local.barnest.app")
    let hidden = try controller.apply(hiding: ["com.example.alpha", "com.example.beta", "com.apple.controlcenter", "local.barnest.app", "unknown"])
    try check(hidden == ["com.example.alpha"], "only originally enabled third-party app becomes owned")
    try check(storage.current.allowed("com.example.alpha") == false, "selected app hidden")
    try check(storage.current.allowed("com.apple.controlcenter") == true && storage.current.allowed("local.barnest.app") == true, "system and own app untouched")
    let saved = try journal.load()
    try check(saved == hidden, "recovery persisted")
    let noOpWrites = storage.writes
    try controller.apply(hiding: hidden)
    try check(storage.writes == noOpWrites, "repeated hide is idempotent")
    let encoded = try storage.current.encoded()
    let plist = try PropertyListSerialization.propertyList(from: encoded, format: nil) as! [Any]
    try check((plist[1] as? [String: Any])?["unknownField"] as? String == "preserve-me", "unknown record fields preserved")
    try check((plist.last as? [String: Any])?["custom"] as? String == "value", "unknown application locations preserved")
    try controller.restore()
    let restored = try journal.load()
    try check(storage.current.allowed("com.example.alpha") == true && restored.isEmpty, "show all restores managed switch and clears journal")
    try check(storage.current.allowed("com.example.beta") == false, "user-disabled app stays disabled")
    storage.writeThenFail = true
    do { try controller.apply(hiding: ["com.example.alpha"]); throw Failure() }
    catch VisibilityError.write {}
    let crashJournal = try journal.load()
    try check(storage.current.allowed("com.example.alpha") == false && crashJournal.contains("com.example.alpha"), "partial write leaves recovery information")
    storage.writeThenFail = false
    let restarted = VisibilityController(storage: storage, recovery: journal, ownID: "local.barnest.app")
    try restarted.restore()
    try check(storage.current.allowed("com.example.alpha") == true, "new process can recover after interruption")
    storage.ignoreWrite = true
    do { try controller.apply(hiding: ["com.example.alpha"]); throw Failure() }
    catch VisibilityError.verification {}
    let mismatchJournal = try journal.load()
    try check(mismatchJournal.contains("com.example.alpha"), "failed read-back is reported and recovery retained")
    storage.ignoreWrite = false
    try controller.restore()
    do { _ = try document(record("dup", allowed: true) + record("dup", allowed: false)); throw Failure() }
    catch VisibilityError.duplicate { print("PASS: duplicate identifiers rejected") }
    do { _ = try document(["odd"]); throw Failure() }
    catch VisibilityError.format { print("PASS: malformed array rejected") }
    try Data("corrupt".utf8).write(to: journal.url)
    let before = storage.writes
    do { try controller.apply(hiding: ["com.example.alpha"]); throw Failure() }
    catch VisibilityError.recovery {}
    try check(storage.writes == before, "damaged recovery journal prevents system writes")
}
do { try run(); print("All visibility tests passed") }
catch { print("TEST FAILURE: \(error)"); exit(1) }
