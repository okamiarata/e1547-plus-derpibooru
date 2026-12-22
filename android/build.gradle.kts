allprojects {
    repositories {
        google()
        mavenCentral()
    }

    configurations.all {
        resolutionStrategy.dependencySubstitution {
            // Replaces Play dependant cronet with embdedded.
            // See: https://pub.dev/packages/cronet_http#use-embedded-cronet
            // This is a work-around for using dart-define.
            // Keep the version in sync with cronet_http's android/build.gradle
            substitute(module("com.google.android.gms:play-services-cronet"))
                .using(module("org.chromium.net:cronet-embedded:143.7445.0"))
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// §914: flutter_avif_android declares Java 11 compileOptions but no
// kotlinOptions, so its Kotlin tasks default to the JDK 17 target and
// Gradle fails with inconsistent JVM target compatibility. Align every
// subproject with the app module (Java/Kotlin 17). Registered before
// evaluationDependsOn below, which evaluates projects eagerly.
subprojects {
    val alignJvmTarget = {
        extensions.findByType(com.android.build.gradle.BaseExtension::class.java)?.apply {
            compileOptions {
                sourceCompatibility = JavaVersion.VERSION_17
                targetCompatibility = JavaVersion.VERSION_17
            }
        }
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
            // flutter_avif_android ships the same stub plugin class as
            // both .java and .kt; joint compilation then fails with a
            // redeclaration. Keep the Java stub, drop the Kotlin copy.
            if (project.name == "flutter_avif_android") {
                exclude("**/FlutterAvifPlugin.kt")
            }
        }
    }
    if (state.executed) alignJvmTarget() else afterEvaluate { alignJvmTarget() }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
