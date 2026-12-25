import Foundation
import MinutesCore
import Observation

/// 先生ごとに覚えた声と言葉の置き場所。声の特徴は人のものなので、この iPad の中だけに置き、写しも作らない。
@MainActor @Observable
public final class TeacherStore {
    public private(set) var book: TeacherBook
    @ObservationIgnored private let file: URL

    init(data: URL) {
        file = data.appending(path: "teachers.json")
        book = JSONFile.readOrSetAside(TeacherBook.self, at: file).value ?? TeacherBook()
    }

    public func change(_ edit: (inout TeacherBook) -> Void) throws {
        var new = book
        edit(&new)
        guard new != book else { return }
        try JSONFile.write(new, to: file)
        book = new
    }
}
