import BrightLightsExtraction
import Foundation
import Testing

struct PageIconTests {
  @Test func ordersAndResolvesRasterIcons() {
    let html = """
      <script>const marker = "<!--";</script>
      <!-- <link rel="apple-touch-icon" href="/old.png"> -->
      <link title="A > B" rel="icon" sizes="512x512" href="/big.png">
      <LINK HREF='../touch.png' REL='apple-touch-icon'>
      <link rel="apple-touch-icon-precomposed" sizes="240x240" href="/larger.png">
      <link rel="shortcut icon" sizes="32x32" href="/small.ico">
      <link rel="icon" type="image/svg+xml" href="/vector">
      <link rel="icon" href="/other.svg">
      <link rel="mask-icon" href="/mask.png">
      <link rel="icon" href="data:image/png;base64,AAAA">
      """
    let url = URL(string: "https://example.test/lists/page")!
    #expect(PageIcon.candidates(in: html, pageURL: url).map(\.absoluteString) == [
      "https://example.test/larger.png", "https://example.test/touch.png",
      "https://example.test/big.png", "https://example.test/small.ico"
    ])
    #expect(PageIcon.candidates(in: "<html></html>", pageURL: url).isEmpty)
  }
}
