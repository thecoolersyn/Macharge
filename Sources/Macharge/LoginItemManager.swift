import Foundation
import ServiceManagement

enum LoginItemManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

extension Notification.Name {
    static let minimizeToTrayChanged = Notification.Name("com.macharge.minimizeToTrayChanged")
    static let showMainWindow = Notification.Name("com.macharge.showMainWindow")
    static let hideMainWindow = Notification.Name("com.macharge.hideMainWindow")
}
