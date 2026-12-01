# 版本規則

目前穩定版本為 **1.0**。下一個版本使用 **1.1**，之後依序遞增。

- 對外版本名稱、README、下載檔名、GitHub Release 與標籤都使用相同格式，例如 `1.0`。
- Flutter 與 Apple 平台使用三段式版本：對外版本 1.0 對應 1.0.0。
- Android `versionCode` 與各平台建置號每次都遞增，不因產品版本格式改變而重設。
- 版本來源是 `version.json`。目前 1.0 的建置號為 80；下一版可執行 `tools/set-version.ps1 -Version 1.1`。
- 發布新版本前，先檢查 Dart 分析、Android 建置、APK 內四家業者資源與路線／播報切換，再發布。只發布通過檢查的穩定版。
- 第三方套件、Flutter SDK、Gradle 等依賴版本不屬於產品版本，不要一併替換。
