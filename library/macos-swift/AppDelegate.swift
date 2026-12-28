import AppKit
import Foundation

@MainActor
final class WLAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {}

    @objc func menuItemAction(_ sender: Any?) {
        let targetWindow = (NSApp.keyWindow?.delegate as? WLWindow)
            ?? (NSApp.mainWindow?.delegate as? WLWindow)
        if let targetWindow {
            targetWindow.menuItemAction(sender)
        } else if let menuItem = sender as? NSMenuItem,
                  let actionObj = menuItem.representedObject as? WLAction {
            var event = wl_Event()
            event.handled = false
            event.eventType = wl_kEventTypeAction
            event.actionEvent.id = actionObj.id
            event.actionEvent.action = toUnretainedHandle(actionObj)
            AppState.shared.dispatchEvent(window: nil, event: &event, userData: nil)
        }
    }
}

final class MainThreadExecutor: NSObject {
    private let callback: wl_VoidCallback
    private let param: UnsafeMutableRawPointer?

    init(callback: wl_VoidCallback, param: UnsafeMutableRawPointer?) {
        self.callback = callback
        self.param = param
        super.init()
    }

    @objc func executeCallback() {
        callback(param)
    }
}
