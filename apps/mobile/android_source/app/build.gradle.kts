plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "vn.tando.tando"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "vn.tando.tando"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    flavorDimensions += "channel"
    productFlavors {
        create("admin") {
            dimension = "channel"
            applicationId = "vn.tando.sales"
            resValue("string", "app_name", "Tân Đô Sales")
        }
        create("customer") {
            dimension = "channel"
            applicationId = "vn.tando.order"
            resValue("string", "app_name", "Tân Đô Order")
        }
    }
    // No debug-signing fallback for release. Durable release keys in LOT 01.
}

flutter {
    source = "../.."
}
