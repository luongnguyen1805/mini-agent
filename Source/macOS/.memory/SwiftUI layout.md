# SwiftUI layout

## Vertical `fixedSize` in the detail column blanks the window

- Symptom: soon after a selection, the sidebar list, search field and bottom tab bar disappear together with the detail's native controls. Only window chrome and the large detail page remain visible. It looks like a WebKit or split-view bug but is neither.
- Cause: `.fixedSize(horizontal: false, vertical: true)` on wrapping text content, with no minimum column width. When the column width is very small, the section's ideal height grows huge. The whole SwiftUI root is then laid out taller than the window and centred, so the top and bottom content go off-screen.
- Rule: give a content-sized top section `layoutPriority(1)` instead of a vertical `fixedSize`, and set `navigationSplitViewColumnWidth(min:)` on the detail column.
- Diagnosis tip: swap the suspect view for a native placeholder of the same size. If the placeholder ignores the container's vertical padding, the content is overflowing the window, not failing to draw.

## WKWebView minimum width (2026-11-19)
- A SwiftUI `ScrollView(.horizontal)` around a wider `WKWebView` representable showed no scroller and did not scroll (user report): the web view takes the scroll events, and overlay scrollers stay hidden.
- Rule: put the minimum width in the page itself (a user script that sets `min-width` on `document.documentElement`), so WebKit's own scroller handles horizontal scrolling.
