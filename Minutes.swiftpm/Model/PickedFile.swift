import CoreTransferable
import MinutesCore
import UniformTypeIdentifiers

/// ほかのアプリから運んできた録音や、「写真」で選んだ動画。元のファイルは後で消えるので、受け取った時に写しておく。
public struct PickedFile: Transferable {
    var copy: ImportedRecording.Copy

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .audio) { try PickedFile(copy: ImportedRecording.copy($0.file)) }
        FileRepresentation(importedContentType: .movie) { try PickedFile(copy: ImportedRecording.copy($0.file)) }
    }
}
