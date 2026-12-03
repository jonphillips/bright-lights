import BrightLightsExtraction
import Foundation
import Testing

@Suite struct PreviewImageReaderTests {
  @Test func metadataPriorityBeatsDocumentOrderAndReadsAttributeOrders() {
    let html = #"<meta content='https://cdn.example.test/twitter.jpg' name='twitter:image'><meta content="https://cdn.example.test/open.jpg" property="og:image">"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test/page")!)?.absoluteString
      == "https://cdn.example.test/open.jpg")
  }

  @Test func resolvesRelativeAndProtocolRelativeURLsAndDecodesEntities() {
    let html = #"<meta property='og:image' content='../photo?a=1&amp;b=2'>"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test/path/page")!)?.absoluteString
      == "https://example.test/photo?a=1&b=2")
    let protocolRelative = #"<meta name="twitter:image" content="//cdn.example.test/photo.jpg">"#
    #expect(PreviewImageReader.imageURL(in: protocolRelative, pageURL: URL(string: "https://example.test")!)?.scheme == "https")
  }

  @Test func readsJSONLDStringArraysImageObjectsAndGraph() {
    let html = #"<script type="application/ld+json">{"@graph":[{"image":{"url":"/graph.jpg"}}]}</script>"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test/page")!)?.absoluteString
      == "https://example.test/graph.jpg")
    let array = #"<script type="application/ld+json">{"image":["data:image/png;base64,AA",{"url":"https://cdn.example.test/usable.jpg"}]}</script>"#
    #expect(PreviewImageReader.imageURL(in: array, pageURL: URL(string: "https://example.test")!)?.absoluteString
      == "https://cdn.example.test/usable.jpg")
  }

  @Test func readsJSONLDImageStringAndReturnsNilWhenNoPreviewExists() {
    let html = #"<script type="application/ld+json">{"image":"/restaurant.jpg"}</script>"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test/page")!)?.absoluteString
      == "https://example.test/restaurant.jpg")
    #expect(PreviewImageReader.imageURL(in: "<html><title>Sample place</title></html>",
      pageURL: URL(string: "https://example.test")!) == nil)
  }

  @Test func ignoresNonHTTPAndDataURLsAndSupportsLegacyTwitterSource() {
    let html = #"<meta property="og:image" content="data:image/png;base64,AA"><meta name="twitter:image:src" content="https://cdn.example.test/legacy.jpg">"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test")!)?.absoluteString
      == "https://cdn.example.test/legacy.jpg")
    #expect(PreviewImageReader.imageURL(in: "<meta property='og:image' content='ftp://example.test/photo'>",
      pageURL: URL(string: "https://example.test")!) == nil)
  }

  @Test func aPrefixedAttributeDoesNotStandInForTheRealOne() {
    let html = #"<meta data-name="twitter:image" name="description" content="Sample"><meta data-content="https://cdn.example.test/wrong.jpg" property="og:image" content="https://cdn.example.test/right.jpg">"#
    #expect(PreviewImageReader.imageURL(in: html, pageURL: URL(string: "https://example.test")!)?.absoluteString
      == "https://cdn.example.test/right.jpg")
  }
}
