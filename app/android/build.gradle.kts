allprojects {
    repositories {
        google()
        mavenCentral()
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
// Some plugins pin an older compileSdk in their own build.gradle
// (passkeys_doctor: 35) while device_info_plus and package_info_plus require
// 36+, which fails checkDebugAarMetadata. Raise it for every Android module.
// Must be registered before evaluationDependsOn(":app") below, otherwise
// :app is already evaluated and afterEvaluate throws.
val minPluginCompileSdk = 36
subprojects {
    afterEvaluate {
        extensions.findByName("android")?.withGroovyBuilder {
            val current = getProperty("compileSdk") as? Int ?: 0
            if (current < minPluginCompileSdk) {
                setProperty("compileSdk", minPluginCompileSdk)
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
