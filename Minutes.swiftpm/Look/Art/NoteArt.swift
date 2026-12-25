// design/note.js から作ったもの。絵を直す時は、元のファイルを直してから node design/export.mjs を動かす。

enum NoteArt {
    static let colors = ##"{"day":{"page":"#FBFAF5","card":"#FFFFFF","rule":"#CFE0EE","margin":"#E9A8A2","ink":"#2A2D31","faint":"#666B73","pen":"#1F4E9E","supplement":"#FFF3D1","accent":"#1F5FBF","onAccent":"#FFFFFF","record":"#C8322B","onRecord":"#FFFFFF","paperAccent":"#1F5FBF","red":"#C0392B","blue":"#2C62B4","green":"#2E7D4F","orange":"#B9591A","purple":"#7A4AA8","teal":"#1E7F86","brown":"#8A5A34","pink":"#C2497B","indigo":"#43479E","mint":"#2F8F77","yellow":"#D9A520","important":"#B3540A","exam":"#BA1C1C","homework":"#1C4FD9","unclear":"#7D21CF"},"night":{"page":"#1A1B1E","card":"#26282C","rule":"#2E3A46","margin":"#7A4343","ink":"#E6E4DE","faint":"#A3A7AE","pen":"#9BBCF5","supplement":"#3A3322","accent":"#8FB8FF","onAccent":"#10233F","record":"#FF7A70","onRecord":"#2A0B09","paperAccent":"#1F5FBF","red":"#FF8A80","blue":"#8FB8FF","green":"#8FD6A8","orange":"#FFB37A","purple":"#CBA6F2","teal":"#7FD3D8","brown":"#D9B08C","pink":"#F5A3C3","indigo":"#AEB4F7","mint":"#8FE0C8","yellow":"#F0CB62","important":"#C4660F","exam":"#CF3A3A","homework":"#3D6AE6","unclear":"#8D3FDB"}}"##

    static let scenes: [String: String] = [:]
}
