// node design/export.mjs で作る。

extension ArtBook {
    /// デザインの名前から、色と絵の JSON
    static let all: [String: (colors: String, scenes: [String: String])] = [
        "note": (NoteArt.colors, NoteArt.scenes),
        "board": (BoardArt.colors, BoardArt.scenes),
        "station": (StationArt.colors, StationArt.scenes),
        "stars": (StarsArt.colors, StarsArt.scenes),
        "tape": (TapeArt.colors, TapeArt.scenes),
        "ink": (InkArt.colors, InkArt.scenes),
    ]
}
