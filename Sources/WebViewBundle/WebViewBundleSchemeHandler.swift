import Foundation

#if canImport(WebKit)
  import WebKit

  /// A `WKURLSchemeHandler` that serves WebViewBundle resources for a single
  /// scheme by routing requests to a UniFFI handler.
  ///
  /// A response body larger than the protocol's part size is streamed: its first
  /// part comes with the response, and the rest are read from the bundle one part
  /// at a time and handed to the task as they are read, so the app holds at most
  /// about one part of it.
  @MainActor
  final class WebViewBundleSchemeHandler: NSObject, WKURLSchemeHandler {
    private let handler: any WebViewBundleRequestHandler
    private let onError: (@Sendable (any Swift.Error) -> Void)?

    // Touched only on the main actor (WebKit start/stop and the response parts
    // are all handled there).
    private var activeTasks = Set<ObjectIdentifier>()

    nonisolated init(
      handler: any WebViewBundleRequestHandler,
      onError: (@Sendable (any Swift.Error) -> Void)? = nil
    ) {
      self.handler = handler
      self.onError = onError
      super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
      let id = ObjectIdentifier(urlSchemeTask)
      activeTasks.insert(id)

      let request = urlSchemeTask.request
      let method = HttpMethod.from(request.httpMethod)
      let uri = request.url?.absoluteString ?? ""
      let headers = request.allHTTPHeaderFields
      let body = request.httpBody
      let url = request.url ?? URL(string: "about:blank")!
      let handler = self.handler

      // Inherits the main actor; each `await` lets the FFI handler run off-main
      // (it is `nonisolated`) and resumes here back on the main actor. Start, stop
      // and every part are serialized on the main actor, so checking
      // `activeTasks` before feeding the task is race-free: a stopped task is
      // never fed.
      Task {
        do {
          let response = try await handler.handle(
            method: method, uri: uri, headers: headers, body: body)
          guard activeTasks.contains(id) else { return }
          urlSchemeTask.didReceive(response.makeURLResponse(url: url))
          urlSchemeTask.didReceive(response.chunk())
          if !response.isDone() {
            while let part = try await response.next() {
              // Stopped: drop the response, which releases the bundle file.
              guard activeTasks.contains(id) else { return }
              urlSchemeTask.didReceive(part)
            }
          }
          guard activeTasks.remove(id) != nil else { return }
          urlSchemeTask.didFinish()
        } catch {
          guard activeTasks.remove(id) != nil else { return }
          onError?(error)
          urlSchemeTask.didFailWithError(error)
        }
      }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
      activeTasks.remove(ObjectIdentifier(urlSchemeTask))
    }
  }
#endif
