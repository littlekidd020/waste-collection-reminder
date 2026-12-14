plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.compose)
    alias(libs.plugins.serialization)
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
        versionCode = 1
        versionName = "1.0"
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
