import FolioCore
import Observation
import PDFKit
import QuickLook
import SwiftUI
import UIKit
import WebKit

private func scriptLiteral(_ text: String) -> String {
    let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
    return String(decoding: data, as: UTF8.self)
}

/// Lets the reader's buttons act on the web view showing an EPUB chapter.
@Observable
final class EPUBController {
    struct Picked: Decodable {
        let start: Int
        let length: Int
        let text: String
    }

    @ObservationIgnored weak var view: WKWebView?
    var hasSelection = false

    /// Marks the selected words in the page and returns where they sit in the chapter's text.
    func highlightSelection() async -> Picked? {
        guard let view, let json = try? await view.evaluateJavaScript("folioSelection()") as? String else { return nil }
        hasSelection = false
        return try? JSONDecoder().decode(Picked.self, from: Data(json.utf8))
    }

    func find(_ query: String) {
        view?.evaluateJavaScript("window.find(\(scriptLiteral(query)),false,false,true);")
    }
}

/// One chapter of an EPUB in a web view, restyled with the reader's stylesheet.
struct EPUBPage: UIViewRepresentable {
    let controller: EPUBController
    let bookDirectory: URL
    let chapter: URL
    let spine: [String]
    let css: String
    let banner: String
    let hasNext: Bool
    let start: Double
    let jump: Int
    /// Saved highlights in this chapter as a JSON list of `[start, length]`.
    let marks: String
    let find: String
    let background: UIColor
    let onScroll: (Double) -> Void
    let onNext: () -> Void
    let onOpen: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "folio")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        controller.view = view
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.page = self
        view.backgroundColor = background
        view.scrollView.backgroundColor = background

        if coordinator.loaded != chapter {
            coordinator.loaded = chapter
            coordinator.css = css
            coordinator.jump = jump
            let scripts = view.configuration.userContentController
            scripts.removeAllUserScripts()
            scripts.addUserScript(WKUserScript(source: setupScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            view.loadFileURL(chapter, allowingReadAccessTo: bookDirectory)
            return
        }
        if coordinator.css != css {
            coordinator.css = css
            view.evaluateJavaScript("var s=document.getElementById('folio-style');if(s)s.textContent=\(scriptLiteral(css));")
        }
        if coordinator.jump != jump {
            coordinator.jump = jump
            view.evaluateJavaScript("scrollTo(0,\(start)*(document.documentElement.scrollHeight-innerHeight));")
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "folio")
    }

    private var setupScript: String {
        let next = hasNext ? "<a id=\"folio-next\" class=\"folio\" href=\"folio://next\">Next chapter</a>" : ""
        // shortcut: a selection that starts or ends on an element edge instead of inside text is not highlighted; upgrade if real books show it.
        return """
        function folioNodes(){var w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT,{acceptNode:function(n){
          return n.parentElement&&n.parentElement.closest('.folio')?NodeFilter.FILTER_REJECT:NodeFilter.FILTER_ACCEPT}});
          var all=[],n;while(n=w.nextNode())all.push(n);return all}
        function folioMark(start,length){var pos=0,end=start+length;folioNodes().forEach(function(n){
          var len=n.nodeValue.length,s=Math.max(start,pos),e=Math.min(end,pos+len);
          if(s<e){var r=document.createRange();r.setStart(n,s-pos);r.setEnd(n,e-pos);
            var m=document.createElement('mark');m.className='folio-mark';r.surroundContents(m)}
          pos+=len})}
        function folioSelection(){var sel=getSelection();if(!sel.rangeCount||sel.isCollapsed)return null;
          var r=sel.getRangeAt(0),pos=0,start=-1,end=-1;
          folioNodes().forEach(function(n){if(n===r.startContainer)start=pos+r.startOffset;if(n===r.endContainer)end=pos+r.endOffset;pos+=n.nodeValue.length});
          if(start<0||end<=start)return null;
          var text=sel.toString();sel.removeAllRanges();folioMark(start,end-start);
          return JSON.stringify({start:start,length:end-start,text:text})}
        (function(){
          var style=document.createElement('style');style.id='folio-style';style.textContent=\(scriptLiteral(css));
          (document.head||document.documentElement).appendChild(style);
          var meta=document.createElement('meta');meta.setAttribute('name','viewport');
          meta.setAttribute('content','width=device-width,initial-scale=1,maximum-scale=1');
          (document.head||document.documentElement).appendChild(meta);
          if(!document.body)return;
          document.body.insertAdjacentHTML('afterbegin',\(scriptLiteral(banner)));
          document.body.insertAdjacentHTML('beforeend',\(scriptLiteral(next)));
          \(marks).forEach(function(m){try{folioMark(m[0],m[1])}catch(e){}});
          function place(){var h=document.documentElement.scrollHeight-innerHeight;return h>0?Math.min(1,Math.max(0,scrollY/h)):1}
          function tell(){webkit.messageHandlers.folio.postMessage(place())}
          var last=0,timer=0;
          addEventListener('scroll',function(){clearTimeout(timer);timer=setTimeout(tell,300);var now=Date.now();if(now-last>250){last=now;tell()}},{passive:true});
          document.addEventListener('selectionchange',function(){webkit.messageHandlers.folio.postMessage(getSelection().isCollapsed?'none':'some')});
          addEventListener('load',function(){scrollTo(0,\(start)*(document.documentElement.scrollHeight-innerHeight));tell();
            var wanted=\(scriptLiteral(find));if(wanted)setTimeout(function(){window.find(wanted,false,false,true)},250)});
        })();
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var page: EPUBPage
        var loaded: URL?
        var css = ""
        var jump = 0

        init(_ page: EPUBPage) {
            self.page = page
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if let place = message.body as? Double {
                page.onScroll(place)
            } else if let state = message.body as? String {
                page.controller.hasSelection = state == "some"
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .allow }
            if url.scheme == "folio" {
                page.onNext()
                return .cancel
            }
            guard navigationAction.navigationType == .linkActivated else { return .allow }
            guard url.isFileURL else {
                await UIApplication.shared.open(url)
                return .cancel
            }
            let path = url.path(percentEncoded: false)
            let current = page.chapter.path(percentEncoded: false)
            if path == current { return .allow }
            if let index = page.spine.firstIndex(where: { path.hasSuffix("/" + $0) }) {
                page.onOpen(index)
            }
            return .cancel
        }
    }
}

/// Lets the reader's buttons act on the PDF view.
@Observable
final class PDFController {
    struct Hit: Identifiable {
        let id: Int
        let page: Int
        let line: String
        let selection: PDFSelection
    }

    @ObservationIgnored weak var view: PDFView?
    @ObservationIgnored private var unsaved = false
    var hasSelection = false

    /// Paints the selected words yellow inside the PDF and returns the page and the words.
    func highlightSelection(id: UUID) -> (page: Int, text: String)? {
        guard let view, let document = view.document, let selection = view.currentSelection else { return nil }
        let text = selection.string ?? ""
        guard !text.isEmpty else { return nil }
        var first: Int?
        for line in selection.selectionsByLine() {
            guard let page = line.pages.first else { continue }
            let mark = PDFAnnotation(bounds: line.bounds(for: page), forType: .highlight, withProperties: nil)
            mark.color = UIColor.systemYellow.withAlphaComponent(0.5)
            mark.userName = Importer.markName(id)
            page.addAnnotation(mark)
            if first == nil { first = document.index(for: page) }
        }
        view.clearSelection()
        hasSelection = false
        guard let first else { return nil }
        unsaved = true
        return (first, text)
    }

    func find(_ query: String) -> [Hit] {
        guard let document = view?.document else { return [] }
        let found = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        var hits: [Hit] = []
        for selection in found.prefix(200) {
            guard let page = selection.pages.first else { continue }
            let line = (selection.copy() as? PDFSelection) ?? selection
            line.extendForLineBoundaries()
            hits.append(Hit(id: hits.count, page: document.index(for: page), line: line.string ?? query, selection: selection))
        }
        return hits
    }

    func show(_ selection: PDFSelection) {
        view?.setCurrentSelection(selection, animate: true)
        view?.go(to: selection)
    }

    func text(page: Int) -> String {
        view?.document?.page(at: page)?.string ?? ""
    }

    func reload(_ file: URL, page: Int) {
        guard let view else { return }
        unsaved = false
        view.document = PDFDocument(url: file)
        if let target = view.document?.page(at: page) { view.go(to: target) }
    }

    /// Writes highlights into the file. Done once on the way out, because a long PDF takes a moment to write.
    func saveIfNeeded(to file: URL) {
        guard unsaved, let document = view?.document else { return }
        let draft = file.appendingPathExtension("draft")
        if document.write(to: draft), (try? FileManager.default.replaceItemAt(file, withItemAt: draft)) != nil {
            unsaved = false
        }
    }
}

struct PDFReaderPage: UIViewRepresentable {
    let controller: PDFController
    let file: URL
    let page: Int
    let jump: Int
    let onPage: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, onPage: onPage)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: file)
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .white
        controller.view = view
        context.coordinator.jump = jump
        context.coordinator.show(page, in: view)
        let centre = NotificationCenter.default
        centre.addObserver(context.coordinator, selector: #selector(Coordinator.pageChanged(_:)), name: .PDFViewPageChanged, object: view)
        centre.addObserver(context.coordinator, selector: #selector(Coordinator.selectionChanged(_:)), name: .PDFViewSelectionChanged, object: view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.onPage = onPage
        if context.coordinator.jump != jump {
            context.coordinator.jump = jump
            context.coordinator.show(page, in: view)
        }
    }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    final class Coordinator: NSObject {
        let controller: PDFController
        var onPage: (Int) -> Void
        var jump = 0

        init(controller: PDFController, onPage: @escaping (Int) -> Void) {
            self.controller = controller
            self.onPage = onPage
        }

        func show(_ index: Int, in view: PDFView) {
            guard let document = view.document, let target = document.page(at: index) else { return }
            view.go(to: target)
        }

        @objc func pageChanged(_ note: Notification) {
            guard let view = note.object as? PDFView, let document = view.document, let current = view.currentPage else { return }
            onPage(document.index(for: current))
        }

        @objc func selectionChanged(_ note: Notification) {
            guard let view = note.object as? PDFView else { return }
            controller.hasSelection = !(view.currentSelection?.string ?? "").isEmpty
        }
    }
}

/// Word, Excel, PowerPoint, RTF and text files, shown by the system's own document viewer.
struct DocumentPage: UIViewControllerRepresentable {
    let file: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(file: file)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let file: URL

        init(file: URL) {
            self.file = file
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            file as NSURL
        }
    }
}
