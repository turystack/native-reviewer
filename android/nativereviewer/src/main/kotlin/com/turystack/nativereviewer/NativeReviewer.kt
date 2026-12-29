package com.turystack.nativereviewer

import android.app.Application
import android.os.Build

/**
 * The Review button over an app in development. One line in the application's `onCreate`, before any activity:
 *
 *     NativeReviewer.start(this, app = "shop")
 *
 * It shows up only while `native-reviewer` runs on this computer. Depend on it with `debugImplementation`: a release
 * build has none of it.
 */
public object NativeReviewer {
    private var bar: ReviewBar? = null

    /**
     * @param app The app's name in the records.
     * @param port The one `native-reviewer` was started with.
     */
    public fun start(application: Application, app: String, port: Int = 4748) {
        // Android 10 is the first that tells the windows of an app; Robolectric is a test, with no one to press it.
        if (bar != null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Build.FINGERPRINT == "robolectric") return
        bar = ReviewBar(app, ReviewApi(port)).also(application::registerActivityLifecycleCallbacks)
    }
}
