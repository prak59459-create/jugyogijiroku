// design/note.js から作ったもの。絵を直す時は、元のファイルを直してから node design/export.mjs を動かす。

enum NoteArt {
    static let colors = ##"{"day":{"page":"#FBFAF5","card":"#FFFFFF","rule":"#CFE0EE","margin":"#E9A8A2","ink":"#2A2D31","faint":"#666B73","pen":"#1F4E9E","supplement":"#FFF3D1","accent":"#1F5FBF","onAccent":"#FFFFFF","record":"#C8322B","onRecord":"#FFFFFF"},"night":{"page":"#1A1B1E","card":"#26282C","rule":"#2E3A46","margin":"#7A4343","ink":"#E6E4DE","faint":"#A3A7AE","pen":"#9BBCF5","supplement":"#3A3322","accent":"#8FB8FF","onAccent":"#10233F","record":"#FF7A70","onRecord":"#2A0B09"}}"##

    static let scenes: [String: String] = [:]
}
