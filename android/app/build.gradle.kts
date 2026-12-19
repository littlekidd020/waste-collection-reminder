plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.compose)
    alias(libs.plugins.serialization)
    alias(libs.plugins.play.publisher)
}

android {
    namespace = "nz.bindaynz.app"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }
    defaultConfig {
        applicationId = "nz.bindaynz.app"
        minSdk = 28
        targetSdk = 37
        versionCode = 2
        versionName = "1.0.1"
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    sourceSets.getByName("test").resources.directories.add("src/main/assets")
    // The upload key lives outside the repo. Put these four in ~/.gradle/gradle.properties:
    // bindaynz.upload.storeFile, bindaynz.upload.storePassword, bindaynz.upload.keyAlias,
    // bindaynz.upload.keyPassword. Without them the release build is unsigned.
    val upload = providers.gradleProperty("bindaynz.upload.storeFile").orNull
    if (upload != null) {
        signingConfigs.create("upload") {
            storeFile = file(upload)
            storePassword = providers.gradleProperty("bindaynz.upload.storePassword").get()
            keyAlias = providers.gradleProperty("bindaynz.upload.keyAlias").get()
            keyPassword = providers.gradleProperty("bindaynz.upload.keyPassword").get()
        }
    }
    buildTypes.getByName("release") {
        if (upload != null) signingConfig = signingConfigs.getByName("upload")
        isMinifyEnabled = true
        isShrinkResources = true
        proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
    }
}

// Google Play uploads (Gradle Play Publisher). The service account key lives outside the repo:
// put bindaynz.play.credentials=/absolute/path/to/key.json in ~/.gradle/gradle.properties, or set
// ANDROID_PUBLISHER_CREDENTIALS to the key's JSON. Listing text and images are in src/main/play.
// Releases go to the internal track as drafts until the app has been published once; override
// with --track and --release-status. See android/play/SUBMISSION.md.
play {
    providers.gradleProperty("bindaynz.play.credentials").orNull?.let {
        serviceAccountCredentials.set(file(it))
    }
    defaultToAppBundles.set(true)
    track.set("internal")
    releaseStatus.set(com.github.triplet.gradle.androidpublisher.ReleaseStatus.DRAFT)
}

dependencies {
    implementation(platform(libs.compose.bom))
    implementation(libs.material)
    implementation(libs.icons)
    implementation(libs.activity)
    implementation(libs.navigation)
    implementation(libs.lifecycle)
    implementation(libs.datastore)
    implementation(libs.json)
    implementation(libs.glance)
    implementation(libs.work)
    implementation(libs.camera.core)
    implementation(libs.camera.camera2)
    implementation(libs.camera.lifecycle)
    implementation(libs.camera.view)
    testImplementation(libs.junit)
}
