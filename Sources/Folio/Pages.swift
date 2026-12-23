import PDFKit
import QuickLook
import SwiftUI
import UIKit
import WebKit

/// One chapter of an EPUB in a web view, restyled with the reader's stylesheet.
struct EPUBPage: UIViewRepresentable {
    let bookDirectory: URL
    let chapter: URL
    let spine: [String]
    let css: String
    let banner: String
    let hasNext: Bool
    let start: Double
    let jump: Int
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
            let controller = view.configuration.userContentController
            controller.removeAllUserScripts()
            controller.addUserScript(WKUserScript(source: setupScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            view.loadFileURL(chapter, allowingReadAccessTo: bookDirectory)
            return
        }
        if coordinator.css != css {
            coordinator.css = css
            view.evaluateJavaScript("var s=document.getElementById('folio-style');if(s)s.textContent=\(Self.literal(css));")
        }
        if coordinator.jump != jump {
            coordinator.jump = jump
            view.evaluateJavaScript("scrollTo(0,\(start)*(document.documentElement.scrollHeight-innerHeight));")
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "folio")
    }

    private static func literal(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    private var setupScript: String {
        let next = hasNext ? "<a id=\"folio-next\" class=\"folio\" href=\"folio://next\">Next chapter</a>" : ""
        return """
        (function(){
          var style=document.createElement('style');style.id='folio-style';style.textContent=\(Self.literal(css));
          (document.head||document.documentElement).appendChild(style);
          var meta=document.createElement('meta');meta.setAttribute('name','viewport');
          meta.setAttribute('content','width=device-width,initial-scale=1,maximum-scale=1');
          (document.head||document.documentElement).appendChild(meta);
          if(!document.body)return;
          document.body.insertAdjacentHTML('afterbegin',\(Self.literal(banner)));
          document.body.insertAdjacentHTML('beforeend',\(Self.literal(next)));
          function place(){var h=document.documentElement.scrollHeight-innerHeight;return h>0?Math.min(1,Math.max(0,scrollY/h)):1}
          function tell(){webkit.messageHandlers.folio.postMessage(place())}
          var last=0,timer=0;
          addEventListener('scroll',function(){clearTimeout(timer);timer=setTimeout(tell,300);var now=Date.now();if(now-last>250){last=now;tell()}},{passive:true});
          addEventListener('load',function(){scrollTo(0,\(start)*(document.documentElement.scrollHeight-innerHeight));tell()});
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
            if let place = message.body as? Double { page.onScroll(place) }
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

struct PDFPage: UIViewRepresentable {
    let file: URL
    let page: Int
    let jump: Int
    let onPage: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPage: onPage)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: file)
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .white
        context.coordinator.jump = jump
        context.coordinator.show(page, in: view)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.pageChanged(_:)), name: .PDFViewPageChanged, object: view)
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
        var onPage: (Int) -> Void
        var jump = 0

        init(onPage: @escaping (Int) -> Void) {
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
    }
}

/// Word, RTF and text files, shown by the system's own document viewer.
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
