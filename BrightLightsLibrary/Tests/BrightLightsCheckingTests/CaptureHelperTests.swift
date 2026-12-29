@testable import BrightLightsChecking
import Foundation
import Testing
import WebKit

@Suite struct CaptureHelperTests {
  @Test("The bundled helper stops for each calendar condition")
  @MainActor func stopConditions() async throws {
    for (mode, stop, steps, items) in [
      ("done", CaptureHelperReport.Stop.done, 2, 3),
      ("empty", .noControl, 0, 0),
      ("challenge", .challenge, 0, 1),
      ("still", .noGrowth, 1, 1),
      ("limit", .limit, 8, 9),
      ("limitFive", .limit, 5, 6),
      ("eventuallyStill", .done, 3, 2)
    ] {
      let page = WebPage()
      let html = """
        <!doctype html><html><body><div class="paginationNoneLeft scHidden"></div><script>
        const mode = '\(mode)';
        if (mode !== 'empty') document.body.appendChild(document.createElement('div')).className = 'eventColl-item';
        if (mode === 'challenge') {
          const frame = document.createElement('iframe'); frame.src = 'about:blank#hcaptcha'; document.body.appendChild(frame);
        }
        const timer = window.setTimeout.bind(window);
        window.setTimeout = (callback) => timer(callback, 0);
        let steps = 0;
        Element.prototype.scrollIntoView = function() {
          steps++;
          queueMicrotask(() => {
            if ((mode === 'limit' || mode === 'limitFive') || mode === 'done' || (mode === 'eventuallyStill' && steps === 1)) {
              document.body.appendChild(document.createElement('div')).className = 'eventColl-item';
            }
            if (mode === 'done' && steps === 2) document.querySelector('.paginationNoneLeft').classList.remove('scHidden');
          });
        };
        </script></body></html>
        """
      for try await event in page.load(html: html) { if event == .finished { break } }
      let script = try #require(CaptureHelper.script(named: "spacecraftScroll", maxSteps: mode == "limitFive" ? 5 : nil))
      let result = try await page.callJavaScript(script) as? String
      let report = try #require(CaptureHelperReport(json: result))
      #expect(report.stop == stop)
      #expect(report.steps == steps)
      #expect(report.items == items)
    }
  }

  @Test func helperLimitsCannotBeRaised() throws {
    let capped = try #require(CaptureHelper.script(named: "spacecraftScroll", maxSteps: 999))
    let lower = try #require(CaptureHelper.script(named: "spacecraftScroll", maxSteps: 2))
    #expect(capped.contains("const maxSteps = 8;"))
    #expect(lower.contains("const maxSteps = 2;"))
    #expect(CaptureHelper.script(named: "unknown", maxSteps: nil) == nil)
    #expect(CaptureHelperReport(json: #"{"stop":"done","steps":9,"items":10}"#) == nil)
  }
}
