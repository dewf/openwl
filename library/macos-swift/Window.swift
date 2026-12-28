import AppKit
import Foundation

// Custom NSWindow subclass allowing borderless popup windows to become key and receive mouse/key events
@MainActor
final class WLCustomWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class WLWindow: NSObject, NSWindowDelegate {
    var nsWindow: NSWindow?
    var contentView: WLContentView?
    weak var sheetModalParent: WLWindow?
    var userData: UnsafeMutableRawPointer?
    var width: Int32
    var height: Int32
    private var isClosed: Bool = false

    init(width: Int32, height: Int32, userData: UnsafeMutableRawPointer?) {
        self.width = width
        self.height = height
        self.userData = userData
        super.init()
    }

    var handle: OpaquePointer {
        toUnretainedHandle(self)
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeFocusChange
        event.focusChangeEvent.state = true
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)
    }

    func windowDidResignKey(_ notification: Notification) {
        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeFocusChange
        event.focusChangeEvent.state = false
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeWindowCloseRequest
        event.closeRequestEvent.cancelClose = false
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)
        if event.handled && event.closeRequestEvent.cancelClose {
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        handleCloseCleanup()
    }

    func handleCloseCleanup() {
        guard !isClosed else { return }
        isClosed = true

        if nsWindow == nil, let cv = contentView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.frameDidChangeNotification,
                object: cv
            )
        }

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeWindowDestroyed
        event.destroyEvent.reserved = 0
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)

        nsWindow?.delegate = nil
        nsWindow = nil
        AppState.shared.liveWindows.removeValue(forKey: ObjectIdentifier(self))
    }

    @objc func windowDidResize(_ notification: Notification) {
        guard let cv = contentView else { return }
        let size = cv.frame.size
        let newWidth = Int32(size.width)
        let newHeight = Int32(size.height)

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeWindowResized
        event.resizeEvent.oldWidth = width
        event.resizeEvent.oldHeight = height
        event.resizeEvent.newWidth = newWidth
        event.resizeEvent.newHeight = newHeight
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)

        width = newWidth
        height = newHeight
    }

    func windowDidMove(_ notification: Notification) {
        guard let win = nsWindow else { return }
        let frame = win.frame
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let topY = screenHeight > 0 ? (screenHeight - frame.maxY) : frame.origin.y

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeWindowMoved
        event.moveEvent.x = Int32(frame.origin.x)
        event.moveEvent.y = Int32(topY)
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)
    }

    // MARK: - Menu Action Target

    @objc func menuItemAction(_ sender: Any?) {
        guard let menuItem = sender as? NSMenuItem,
              let actionObj = menuItem.representedObject as? WLAction else {
            return
        }
        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeAction
        event.actionEvent.id = actionObj.id
        event.actionEvent.action = toUnretainedHandle(actionObj)
        AppState.shared.dispatchEvent(window: handle, event: &event, userData: userData)
    }

    // MARK: - Coordinate Conversion

    func pointToScreen(_ point: NSPoint) -> NSPoint {
        guard let win = nsWindow, let cv = contentView else { return point }
        let contentFrame = cv.frame
        let flippedY = contentFrame.size.height - point.y
        let windowRect = NSRect(
            x: point.x + contentFrame.origin.x,
            y: flippedY + contentFrame.origin.y,
            width: 0,
            height: 0
        )
        return win.convertToScreen(windowRect).origin
    }
}

// MARK: - Cursor Wrapper

@MainActor
final class WLCursor {
    let nsCursor: NSCursor

    init(nsCursor: NSCursor) {
        self.nsCursor = nsCursor
    }

    static func resolve(style: wl_CursorStyle) -> NSCursor? {
        switch style {
        case wl_kCursorStyleDefault:
            return .arrow
        case wl_kCursorStyleTextSelect:
            return .iBeam
        case wl_kCursorStyleCross:
            return .crosshair
        case wl_kCursorStyleHandSelect:
            return .pointingHand
        case wl_kCursorStyleUnavailable:
            return .operationNotAllowed
        case wl_kCursorStyleMove:
            return .openHand
        case wl_kCursorStyleResizeLeftRight:
            return .frameResize(position: .left, directions: .all)
        case wl_kCursorStyleResizeUpDown:
            return .frameResize(position: .top, directions: .all)
        case wl_kCursorStyleResizeTopLeftBottomRight:
            return .frameResize(position: .topLeft, directions: .all)
        case wl_kCursorStyleResizeTopRightBottomLeft:
            return .frameResize(position: .topRight, directions: .all)
        case wl_kCursorStyleBusyWait,
             wl_kCursorStyleUpArrow,
             wl_kCursorStylePointerWorking,
             wl_kCursorStyleHelpSelect,
             wl_kCursorStyleLocationSelect,
             wl_kCursorStylePersonSelect,
             wl_kCursorStyleHandwriting:
            return .arrow
        default:
            return nil
        }
    }
}
