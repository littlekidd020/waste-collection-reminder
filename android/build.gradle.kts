buildscript {
    dependencies { classpath(libs.kotlin.plugin) }
}
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.compose) apply false
    alias(libs.plugins.serialization) apply false
    alias(libs.plugins.play.publisher) apply false
}
