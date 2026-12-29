#if canImport(UIKit)
import UIKit

/// The Review button over an app in development. One line in the app's `init`, before any view is made:
///
///     NativeReviewer.start(app: "shop")
///
/// It shows up only while `native-reviewer` runs on this computer. In a release build this does nothing, and the rest is not compiled.
@MainActor
public enum NativeReviewer {
    /// - Parameters:
    ///   - app: The app's name in the records.
    ///   - port: The one `native-reviewer` was started with.
    public static func start(app: String, port: Int = 4748) {
        #if DEBUG
        guard bar == nil, ProcessInfo.processInfo.environment["NATIVE_REVIEWER"] != "off" else { return }
        ScreenReader.prepare()
        bar = ReviewBar(app: app, api: ReviewApi(port: port))
        #endif
    }

    #if DEBUG
    private static var bar: ReviewBar?
    #endif
}
#endif
