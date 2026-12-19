// AppInfo.swift
// Static app metadata. This app has no network code and no self-updater.

import Foundation

enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}
