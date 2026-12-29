// Plugins are declared here once, without applying, so the module resolves native-ui's versions.
plugins {
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.compose) apply false
}

subprojects {
    layout.buildDirectory.set(rootProject.layout.projectDirectory.dir("build/$name"))
}
