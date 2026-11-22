# File polling

- `URL.resourceValues(forKeys:)` caches values on the URL instance until the current thread's run loop turns. Off the main thread (e.g. a `Task.detached` poll) it never turns, so size and modification date stay stale forever. Poll with `stat()` or `FileManager.attributesOfItem(atPath:)` (no cache), or call `removeAllCachedResourceValues()` before each read.
  - Symptom seen: the workflow status page (`OUTPUT/workflow.html`) didn't refresh during a run and only updated after switching tab or package, because a new WebView loaded the file fresh.
- When a WKWebView shows the same file URL again, use `reloadFromOrigin()` rather than another `loadFileURL`, so WebKit doesn't serve a cached copy.
- `PackagePage` gives `WebView` `.id(page)`, so moving between the Manual and the workflow status builds a new WKWebView, as switching tab or package does. A changed revision of the same page still reloads in place.
- To tell a file from the current run apart from an older one, compare its inode change time (`st_ctimespec`) with the run start. A copy that keeps dates (`cp -p`, `ditto`) can back-date the modification date but not the ctime.
