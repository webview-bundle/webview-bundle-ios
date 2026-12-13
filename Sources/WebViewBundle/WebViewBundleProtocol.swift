import Foundation

/// Binds a URL scheme handled inside a `WKWebView` to a WebViewBundle request
/// handler.
///
/// The bundle name is resolved from the first label of the request host, e.g.
/// `app://app.wvb/index.html` -> bundle `"app"`.
///
/// `WKWebView` only allows scheme handlers for non-reserved schemes, so use a
/// custom scheme (not `http`/`https`).
public enum WebViewBundleProtocol: Sendable {
  /// Serves entries from the WebViewBundle source.
  ///
  /// - Parameters:
  ///   - partSize: The size of the parts a response body is read and sent in, about
  ///     (default: 1 MiB). A larger body is streamed to the web view one part at a
  ///     time instead of being read into memory whole.
  ///   - maxRangeLength: The most bytes a response to a range request holds
  ///     (default: ``defaultMaxRangeLength``). A longer range is answered with its
  ///     start, and a media player requests the rest as it needs it. Pass `nil` for
  ///     no limit.
  ///
  ///     `WKURLSchemeTask` has no backpressure: WebKit buffers whatever is sent and
  ///     the page has not read yet. Without a limit, a request for a range of a whole
  ///     large file (`Range: bytes=0-`) is held in the web view's memory.
  case bundle(
    scheme: String,
    partSize: UInt64? = nil,
    maxRangeLength: UInt64? = WebViewBundleProtocol.defaultMaxRangeLength
  )

  /// Proxies requests to local HTTP servers.
  ///
  /// `hosts` maps a virtual host to a local base URL. Unlike
  /// ``bundle(scheme:partSize:maxRangeLength:)``, whose bundle name is the *first
  /// label* of the host, a `hosts` key is matched against the **entire** request
  /// URL host.
  case local(scheme: String, hosts: [String: String])

  /// The default `maxRangeLength` of ``bundle(scheme:partSize:maxRangeLength:)``:
  /// 1000 KiB.
  public static let defaultMaxRangeLength: UInt64 = 1000 * 1024

  /// The URL scheme this protocol handles.
  public var scheme: String {
    switch self {
    case .bundle(let scheme, _, _): return scheme
    case .local(let scheme, _): return scheme
    }
  }

  /// Makes the UniFFI request handler that serves this protocol.
  func makeRequestHandler(source: Source) -> any WebViewBundleRequestHandler {
    switch self {
    case .bundle(_, let partSize, let maxRangeLength):
      return BundleProtocolHandler(
        source: source,
        options: BundleProtocolOptions(partSize: partSize, maxRangeLength: maxRangeLength)
      )
    case .local(_, let hosts):
      return ProxyProtocolHandler(hosts: hosts)
    }
  }
}
