import ServiceManagement

/// "Launch at login", through the system's login-item list (visible in System Settings).
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            print("Ollo (LoginItem.swift): could not change login item: \(error)")
            return false
        }
    }
}
