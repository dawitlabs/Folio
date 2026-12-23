import AVFoundation
import FolioCore
import Observation
import PDFKit
import SwiftUI
import UIKit
import VisionKit

/// Reads text out loud.
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    var speaking = false

    override init() {
        super.init()
        voice.delegate = self
    }

    func speak(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        voice.speak(AVSpeechUtterance(string: text))
        speaking = true
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        speaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}

/// The system's paper scanner. Hands back the scanned pages, or none when cancelled.
struct ScannerView: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(done: done)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void

        init(done: @escaping ([UIImage]) -> Void) {
            self.done = done
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var pages: [UIImage] = []
            for index in 0..<scan.pageCount { pages.append(scan.imageOfPage(at: index)) }
            done(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            done([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            done([])
        }
    }
}

struct SearchSheet: View {
    @Environment(AppModel.self) private var model
    let book: Book
    let pdf: PDFController
    let pickPDF: (PDFController.Hit) -> Void
    let pickEPUB: (TextSearch.Hit, String) -> Void
    @State private var query = ""
    @State private var pdfHits: [PDFController.Hit] = []
    @State private var epubHits: [TextSearch.Hit] = []
    @State private var searched = false
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Search").font(.heading(22)).padding(.top, 26)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Words in this book", text: $query)
                    .focused($typing)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit(run)
                if busy { ProgressView() }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Palette.chip, in: Capsule())
            .padding(.vertical, 14)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if searched && !busy && pdfHits.isEmpty && epubHits.isEmpty {
                        Text("Nothing found for those words.").font(.subheadline).foregroundStyle(.secondary).padding(.top, 20).frame(maxWidth: .infinity)
                    }
                    ForEach(pdfHits) { hit in
                        row(place: "Page \(hit.page + 1)", words: hit.line) { pickPDF(hit) }
                    }
                    ForEach(epubHits) { hit in
                        row(place: "Part \(hit.unit + 1)", words: hit.snippet) { pickEPUB(hit, query) }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .onAppear { typing = true }
    }

    private func run() {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return }
        searched = true
        if book.kind == .pdf {
            pdfHits = pdf.find(wanted)
            return
        }
        busy = true
        let unpacked = model.directory(of: book).appending(path: Importer.unpackedName)
        Task {
            epubHits = await Importer.search(wanted, spine: book.spine, in: unpacked)
            busy = false
        }
    }

    private func row(place: String, words: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(place).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(words).font(.subheadline).lineLimit(3).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}

struct PageThumb: View {
    let document: PDFDocument
    let index: Int
    var size = CGSize(width: 96, height: 128)

    var body: some View {
        Group {
            if let page = document.page(at: index) {
                Image(uiImage: page.thumbnail(of: CGSize(width: size.width * 2, height: size.height * 2), for: .mediaBox))
                    .resizable()
                    .scaledToFit()
            } else {
                Palette.chip
            }
        }
        .frame(width: size.width, height: size.height)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line))
        .accessibilityHidden(true)
    }
}

/// Reorder, delete and cut out pages of a PDF.
struct OrganiseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let book: Book
    let changed: () -> Void
    @State private var document: PDFDocument?
    @State private var order: [Int] = []
    @State private var picked = Set<Int>()
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List(selection: $picked) {
                if let document {
                    ForEach(order, id: \.self) { index in
                        HStack(spacing: 14) {
                            PageThumb(document: document, index: index, size: CGSize(width: 54, height: 72))
                            Text("Page \(index + 1)").font(.body.weight(.medium))
                        }
                    }
                    .onMove { from, to in order.move(fromOffsets: from, toOffset: to) }
                    .onDelete { offsets in order.remove(atOffsets: offsets) }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.replacePages(of: book, order: order) {
                            changed()
                            dismiss()
                        } else {
                            failed = true
                        }
                    }
                    .disabled(order == Array(0..<book.units) || order.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("New PDF from \(picked.count) selected") {
                        guard let document else { return }
                        let pages = order.filter { picked.contains($0) }
                        let cut = Importer.pdf(from: [(document, pages)])
                        Task { await model.addPDF(cut, named: "\(book.title) (\(pages.count) pages)") }
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
            }
            .alert("Could not save the pages", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
        .onAppear {
            document = PDFDocument(url: model.fileURL(of: book))
            order = Array(0..<book.units)
        }
    }
}

/// Pick a second PDF to join onto the end of this one, as a new book.
struct MergeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let book: Book

    var body: some View {
        let others = model.library.shelf(.kind(.pdf), sort: .title).filter { $0.id != book.id }
        VStack(alignment: .leading, spacing: 0) {
            Text("Merge").font(.heading(22)).padding(.top, 26)
            Text("Pick the PDF to add after \(book.title). Both books stay; the result is a new one.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 10)
            if others.isEmpty {
                Text("There is no other PDF on your shelf yet.").font(.subheadline).foregroundStyle(.secondary).padding(.top, 20).frame(maxWidth: .infinity)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(others) { other in
                        Button {
                            merge(with: other)
                        } label: {
                            HStack {
                                Text(other.title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                                Spacer(minLength: 12)
                                Text("\(other.units) pages").font(.subheadline).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func merge(with other: Book) {
        guard let first = PDFDocument(url: model.fileURL(of: book)), let second = PDFDocument(url: model.fileURL(of: other)) else { return }
        let joined = Importer.pdf(from: [(first, Array(0..<first.pageCount)), (second, Array(0..<second.pageCount))])
        Task { await model.addPDF(joined, named: "\(book.title) + \(other.title)") }
        dismiss()
    }
}

/// Every highlight and note, grouped by book.
struct NotesView: View {
    private struct Editing: Identifiable {
        let book: Book
        let highlight: Highlight
        var id: UUID { highlight.id }
    }

    @Environment(AppModel.self) private var model
    let open: (Book, Highlight) -> Void
    @State private var editing: Editing?
    @State private var draft = ""

    var body: some View {
        let books = model.library.books.filter { !$0.highlights.isEmpty }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Notes").font(.heading(34)).kerning(-1).padding(.bottom, 8)
                if books.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "highlighter").font(.system(size: 40, weight: .semibold)).foregroundStyle(Palette.muted)
                        Text("No highlights yet").font(.heading(22))
                        Text("Select words in a PDF or EPUB and tap the highlighter at the top. They collect here, with your notes.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
                }
                ForEach(books) { book in
                    Text(book.title).font(.heading(20)).padding(.top, 22).padding(.bottom, 6)
                    ForEach(book.highlights) { highlight in
                        row(highlight, in: book)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
        .alert("Note", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Your note", text: $draft)
            Button("Save") {
                if let editing {
                    model.update(editing.book.id) { book in
                        if let index = book.highlights.firstIndex(where: { $0.id == editing.highlight.id }) { book.highlights[index].note = draft }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ highlight: Highlight, in book: Book) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Color.yellow).frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(highlight.text).font(.system(.body, design: .serif)).lineLimit(6)
                if !highlight.note.isEmpty {
                    Text(highlight.note).font(.subheadline.weight(.medium))
                }
                Text(book.kind == .pdf ? "Page \(highlight.unit + 1)" : "Part \(highlight.unit + 1)").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Open in book", systemImage: "book") { open(book, highlight) }
                Button(highlight.note.isEmpty ? "Add a note" : "Edit note", systemImage: "square.and.pencil") {
                    draft = highlight.note
                    editing = Editing(book: book, highlight: highlight)
                }
                Button("Delete highlight", systemImage: "trash", role: .destructive) { model.removeHighlight(highlight, from: book) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).foregroundStyle(Palette.muted)
            }
            .accessibilityLabel("Highlight actions")
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { open(book, highlight) }
    }
}
