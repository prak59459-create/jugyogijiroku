import MinutesCore
import MinutesEngine
import MinutesModel
import PencilKit
import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private extension Attachment {
    /// 並べる順。時刻が分からないものは後ろに置く。
    var place: Double { time ?? .infinity }
}

/// 議事録の下の「板書・プリント」。写真、PDF、手書きを付けて見る。
struct AttachmentsSection: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var picked: [PhotosPickerItem] = []
    @State private var takesPhoto = false
    @State private var importsFile = false
    @State private var shown: Attachment?
    @State private var preview: URL?
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let items: [Attachment] = model.attachments.items[id] ?? []
        let photos: [Attachment] = items.filter { $0.kind != .pdf }.sorted { $0.place < $1.place }
        let files: [Attachment] = items.filter { $0.kind == .pdf }
        VStack(alignment: .leading, spacing: 10) {
            Text("板書・プリント").font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.top, 22)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    PhotosPicker(selection: $picked, maxSelectionCount: 20, matching: .images) {
                        Label("写真を付ける", systemImage: "photo.badge.plus")
                    }
                    if CameraPicker.isAvailable { Button("撮る", systemImage: "camera") { takesPhoto = true } }
                    Button("PDF・ファイル", systemImage: "doc.badge.plus") { importsFile = true }
                }
                .buttonStyle(.bordered)
            }
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(photos) { photo($0) }
                    }
                }
            }
            ForEach(files) { file($0) }
        }
        .padding(.leading, margin + 16).padding(.trailing, 24)
        .onChange(of: picked) { attachPicked() }
        .sheet(isPresented: $takesPhoto) { CameraPicker { attach($0) }.ignoresSafeArea() }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { urls.forEach { model.attachFile($0, to: id) } }
        }
        .sheet(item: $shown) { AttachmentViewer(id: id, item: $0) }
        .quickLookPreview($preview)
    }

    private func photo(_ item: Attachment) -> some View {
        Button { shown = item } label: { AttachmentThumbnail(id: id, item: item) }
            .buttonStyle(.plain)
            .contextMenu {
                if let time = item.time { Button("\(Clock.text(time)) から再生", systemImage: "play") { model.play(id, from: time) } }
                Button("外す", systemImage: "trash", role: .destructive) { remove(item) }
            }
    }

    private func file(_ item: Attachment) -> some View {
        let title: String = item.title.isEmpty ? "PDF" : item.title
        return HStack {
            Button { preview = model.attachments.url(item, in: id) } label: { Label(title, systemImage: "doc.richtext") }
            Spacer()
            Button("外す", systemImage: "xmark.circle", role: .destructive) { remove(item) }
                .labelStyle(.iconOnly).foregroundStyle(.secondary)
        }
    }

    private func remove(_ item: Attachment) {
        model.attempt { try model.attachments.remove(item, from: id) }
    }

    private func attach(_ image: UIImage?) {
        takesPhoto = false
        guard let data = image?.jpegData(compressionQuality: 0.9) else { return }
        let time: Double? = model.recorder.lesson?.id == id ? model.recorder.seconds : nil
        model.attachPhoto(data, to: id, time: time)
    }

    private func attachPicked() {
        let chosen = picked
        picked = []
        Task {
            for item in chosen {
                if let data = try? await item.loadTransferable(type: Data.self) { model.attachPhoto(data, to: id) }
            }
        }
    }
}

/// 写真の小さい絵。ファイルを読むのは、画面の外で行う。
struct AttachmentThumbnail: View {
    let id: String
    let item: Attachment
    var size: CGFloat = 140
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.15)
                }
            }
            .frame(width: size, height: size * 0.75)
            .clipShape(.rect(cornerRadius: 8))
            if let time = item.time {
                Text(Clock.text(time)).font(.caption.monospacedDigit()).padding(4).background(.thinMaterial, in: .rect(cornerRadius: 4)).padding(4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(AttachmentText.label(item.kind))\(item.time.map { "、\(Clock.text($0))" } ?? "")")
        .task(id: item.file) {
            let url = model.attachments.url(item, in: id), side = size * 2
            image = await Task.detached(priority: .utility) { () -> UIImage? in
                if item.kind == .drawing {
                    guard let data = try? Data(contentsOf: url), let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty else { return nil }
                    return drawing.image(from: drawing.bounds, scale: 1)
                }
                return UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: side, height: side * 0.75))
            }.value
        }
    }
}

/// 写真を大きく見る。読み取った文字も出す。
struct AttachmentViewer: View {
    let id: String
    let item: Attachment
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var zoom: CGFloat = 1

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: 900 * zoom)
                        .gesture(MagnifyGesture().onChanged { zoom = min(max($0.magnification, 0.5), 4) })
                }
                if !item.text.isEmpty {
                    Text(item.text).textSelection(.enabled).padding().frame(maxWidth: 900, alignment: .leading)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let time = item.time {
                    ToolbarItem(placement: .primaryAction) {
                        Button("この時刻から再生", systemImage: "play") {
                            model.play(id, from: time)
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } }
            }
            .task {
                let url = model.attachments.url(item, in: id), kind = item.kind
                image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    guard kind == .drawing else { return UIImage(contentsOfFile: url.path) }
                    guard let data = try? Data(contentsOf: url), let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty else { return nil }
                    return drawing.image(from: drawing.bounds, scale: 2)
                }.value
            }
        }
    }
}

extension AttachmentViewer {
    private var title: String {
        let label = AttachmentText.label(item.kind)
        guard let time = item.time else { return label }
        return "\(label)（\(Clock.text(time))）"
    }
}

/// 文字起こしの間に出す、その時刻に撮った写真
struct PhotoStrip: View {
    let id: String
    let items: [Attachment]
    @State private var shown: Attachment?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    Button { shown = item } label: { AttachmentThumbnail(id: id, item: item, size: 180) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 6)
        .sheet(item: $shown) { AttachmentViewer(id: id, item: $0) }
    }
}

/// 録音中に、板書を撮る。録音の時刻と一緒に残す。
public struct BoardCameraButton: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @State private var takesPhoto = false

    public var body: some View {
        if CameraPicker.isAvailable, let id = model.recorder.lesson?.id {
            Button { takesPhoto = true } label: {
                Label("板書を撮る", systemImage: "camera").lineCap(1).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .sheet(isPresented: $takesPhoto) {
                // 撮り始めた時刻に置く
                let time = model.recorder.seconds
                CameraPicker { image in
                    takesPhoto = false
                    if let data = image?.jpegData(compressionQuality: 0.9) { model.attachPhoto(data, to: id, time: time) }
                }
                .ignoresSafeArea()
            }
        }
    }
}

/// 議事録の上に重ねる手書き。手書きにした時だけ書け、ほかの時は見るだけ。
struct InkLayer: UIViewRepresentable {
    let id: String
    var isEditing: Bool
    /// 指でも書く。オフなら Apple Pencil だけで書き、指では動かせる。
    var fingerDraws: Bool
    @Environment(AppModel.self) private var model

    func makeCoordinator() -> Coordinator { Coordinator(id: id, model: model) }

    func makeUIView(context: Context) -> InkCanvas {
        let canvas = InkCanvas()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.delegate = context.coordinator
        context.coordinator.load(into: canvas)
        canvas.onLayout = { [weak coordinator = context.coordinator, weak canvas] in
            if let canvas { coordinator?.fit(canvas) }
        }
        return canvas
    }

    func updateUIView(_ canvas: InkCanvas, context: Context) {
        canvas.drawingPolicy = fingerDraws ? .anyInput : .pencilOnly
        canvas.isUserInteractionEnabled = isEditing
        context.coordinator.show(isEditing, on: canvas)
    }

    static func dismantleUIView(_ canvas: InkCanvas, coordinator: Coordinator) {
        coordinator.saveNow(canvas)
        coordinator.show(false, on: canvas)
    }

    final class InkCanvas: PKCanvasView {
        var onLayout: () -> Void = {}

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout()
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        private let id: String
        private weak var model: AppModel?
        private let picker = PKToolPicker()
        private var saveTask: Task<Void, Never>?
        /// 今の線を書いた時のページの幅
        private var width: Double?
        private var isLoading = false
        private var isChanged = false

        init(id: String, model: AppModel) {
            self.id = id
            self.model = model
        }

        func load(into canvas: PKCanvasView) {
            guard let model, let item = model.attachments.drawing(for: id), let data = try? Data(contentsOf: model.attachments.url(item, in: id)),
                  let drawing = try? PKDrawing(data: data) else { return }
            isLoading = true
            canvas.drawing = drawing
            isLoading = false
            width = item.width
        }

        /// ページの幅が変わったら、線も同じ割合で大きさを変える
        func fit(_ canvas: PKCanvasView) {
            let now = Double(canvas.bounds.width)
            guard now > 0 else { return }
            guard let old = width else { return width = now }
            guard abs(old - now) > 1 else { return }
            let scale = CGFloat(now / old)
            isLoading = true
            canvas.drawing = canvas.drawing.transformed(using: CGAffineTransform(scaleX: scale, y: scale))
            isLoading = false
            width = now
        }

        func show(_ isEditing: Bool, on canvas: PKCanvasView) {
            picker.setVisible(isEditing, forFirstResponder: canvas)
            if isEditing {
                picker.addObserver(canvas)
                canvas.becomeFirstResponder()
            } else if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isLoading else { return }
            isChanged = true
            saveTask?.cancel()
            saveTask = Task { [weak self, weak canvasView] in
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let canvasView else { return }
                self?.saveNow(canvasView)
            }
        }

        func saveNow(_ canvas: PKCanvasView) {
            guard isChanged, let model else { return }
            isChanged = false
            let drawing = canvas.drawing, page = Double(canvas.bounds.width)
            let image = drawing.bounds.isEmpty ? nil : drawing.image(from: drawing.bounds, scale: 1)
            model.saveDrawing(drawing.dataRepresentation(), width: width ?? page, image: image, for: id)
        }
    }
}

/// 表を作って、議事録に入れる
struct TableMaker: View {
    var onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rows = 3
    @State private var columns = 3
    @State private var cells: [[String]] = Array(repeating: Array(repeating: "", count: 3), count: 3)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("\(rows)行（1 行目は見出し）", value: $rows, in: 2...15)
                    Stepper("\(columns)列", value: $columns, in: 2...6)
                }
                Section("中身") {
                    ScrollView(.horizontal) {
                        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                            ForEach(0..<rows, id: \.self) { row in
                                GridRow {
                                    ForEach(0..<columns, id: \.self) { column in field(row, column) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("表を入れる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("入れる") {
                        onInsert(MinutesText.table(table))
                        dismiss()
                    }
                }
            }
        }
    }

    private func field(_ row: Int, _ column: Int) -> some View {
        let hint: String = row == 0 ? "見出し" : ""
        let weight: Font.Weight = row == 0 ? Font.Weight.bold : Font.Weight.regular
        return TextField(hint, text: cell(row, column)).textFieldStyle(.roundedBorder).frame(width: 150).fontWeight(weight)
    }

    private func value(_ row: Int, _ column: Int) -> String { row < cells.count && column < cells[row].count ? cells[row][column] : "" }

    private var table: [[String]] {
        (0..<rows).map { row -> [String] in (0..<columns).map { column -> String in value(row, column) } }
    }

    private func cell(_ row: Int, _ column: Int) -> Binding<String> {
        Binding(get: { value(row, column) }, set: { text in
            while cells.count <= row { cells.append([]) }
            while cells[row].count <= column { cells[row].append("") }
            cells[row][column] = text
        })
    }
}

extension LineMark.Color {
    public var tint: SwiftUI.Color {
        switch self {
        case .yellow: SwiftUI.Color.yellow
        case .pink: SwiftUI.Color.pink
        case .blue: SwiftUI.Color.cyan
        case .green: SwiftUI.Color.green
        }
    }
}
