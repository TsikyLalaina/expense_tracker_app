# expense_tracker_app

Smart personal expense tracker built with Flutter. Track expenses, analyze spending with charts, scan receipts (OCR), and securely store data locally.

[![Flutter](https://img.shields.io/badge/Flutter-blue?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![iOS](https://img.shields.io/badge/iOS-000000?logo=apple&logoColor=white)](https://developer.apple.com)
[![Web](https://img.shields.io/badge/Web-4285F4?logo=google-chrome&logoColor=white)](https://flutter.dev/multi-platform/web)
[![Hive](https://img.shields.io/badge/Hive-FFAC00?logo=hive-blockchain&logoColor=white)](https://docs.hivedb.dev/)
[![ML Kit](https://img.shields.io/badge/ML%20Kit-1A73E8?logo=google&logoColor=white)](https://developers.google.com/ml-kit)

## 📸 Screenshots

![App Screenshot](./Screenshot_2025-11-03-11-47-14-732_com.example.expense_tracker_app.png)

## ✨ Features

- 🧾 **Expense management**: Create, edit, delete, and categorize expenses
- 📊 **Analytics**: Interactive charts and insights (fl_chart)
- 📷 **Receipt scanning**: Extract text from images via Google ML Kit OCR
- 🤖 **On-device ML**: TFLite-ready for future categorization models
- 💾 **Local storage**: Fast, secure local persistence with Hive
- 🏦 **Bank link (sandbox)**: In-app web view for mock bank connections
- 📤 **Export & share**: Share data and reports (share_plus)

## 🧰 Tech Stack

- **Framework**: Flutter
- **State management**: provider
- **Storage**: hive, hive_flutter
- **ML / OCR**: google_mlkit_text_recognition, tflite_flutter
- **UI / Charts**: fl_chart
- **Utilities**: image_picker, permission_handler, path_provider, share_plus, http, webview_flutter, flutter_secure_storage

## 🗂️ Project Structure (high level)

- `lib/` Application code
- `lib/models/` Data models (e.g., expense)
- `lib/screens/` UI screens (e.g., analytics)
- `assets/ml/` On-device ML assets

## ✅ Requirements

- Flutter SDK installed
- Dart SDK compatible with this project (see `pubspec.yaml`, `environment.sdk`)
- Android Studio / Xcode for platform builds

## 🚀 Getting Started

1. Clone the repo
2. Install packages
   ```bash
   flutter pub get
   ```
3. Run on a specific device (with verbose logs)
   ```bash
   flutter devices
   flutter run -d <DEVICE_ID> -v
   ```

### 🏗️ Build

- Android (APK)
  ```bash
  flutter build apk --release
  ```
- iOS
  ```bash
  flutter build ios --release
  ```

## ⚙️ Configuration & Permissions

- Camera/Photos and Storage permissions are required for receipt scanning and image picking
- ML assets are located under `assets/ml/` and declared in `pubspec.yaml`

## 🧪 Testing

```bash
flutter test
```

## 🛠️ Troubleshooting

- If builds fail, run:
  ```bash
  flutter clean && flutter pub get
  ```
- Ensure a device/simulator is available via `flutter devices`
- Grant necessary runtime permissions on the device

## 🙏 Acknowledgements

- Flutter team and ecosystem maintainers
- Packages: provider, hive, fl_chart, google_mlkit_text_recognition, tflite_flutter, share_plus, and more (see `pubspec.yaml`)
