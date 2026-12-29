// The Android side of @turystack/native-reviewer: the :nativereviewer library. It depends on Compose alone, never on
// native-ui: it reads any app.
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
    // native-ui's own versions (AGP, Kotlin, Compose BOM, JUnit), so nothing here resolves a version of its own.
    versionCatalogs {
        create("libs") { from(files("../../native-ui/android/gradle/libs.versions.toml")) }
    }
}

rootProject.name = "native-reviewer-android"

include(":nativereviewer")
