import AppKit
import Foundation

// MARK: - Opaque C Handle Bridging

@inline(__always)
func toRetainedHandle<T: AnyObject>(_ obj: T) -> OpaquePointer {
    OpaquePointer(Unmanaged.passRetained(obj).toOpaque())
}

@inline(__always)
func toUnretainedHandle<T: AnyObject>(_ obj: T) -> OpaquePointer {
    OpaquePointer(Unmanaged.passUnretained(obj).toOpaque())
}

@inline(__always)
func fromUnretainedHandle<T: AnyObject>(_ ptr: OpaquePointer, as type: T.Type = T.self) -> T {
    Unmanaged<T>.fromOpaque(UnsafeRawPointer(ptr)).takeUnretainedValue()
}

@inline(__always)
@discardableResult
func releaseHandle<T: AnyObject>(_ ptr: OpaquePointer, as type: T.Type = T.self) -> T {
    Unmanaged<T>.fromOpaque(UnsafeRawPointer(ptr)).takeRetainedValue()
}

@inline(__always)
func assumeMainActor<T>(_ body: @MainActor () -> T) -> T {
    precondition(Thread.isMainThread, "OpenWL UI API must be called on the main thread")
    return withoutActuallyEscaping(body) { escapableBody in
        typealias NonisolatedBody = () -> T
        let fn = unsafeBitCast(escapableBody, to: NonisolatedBody.self)
        return fn()
    }
}

@inline(__always)
func allocateCString(_ string: String) -> UnsafePointer<CChar> {
    let utf8 = Array(string.utf8CString)
    let buf = UnsafeMutablePointer<CChar>.allocate(capacity: utf8.count)
    buf.initialize(from: utf8, count: utf8.count)
    return UnsafePointer(buf)
}

@inline(__always)
func deallocateCString(_ ptr: UnsafePointer<CChar>?) {
    guard let ptr else { return }
    UnsafeMutablePointer(mutating: ptr).deallocate()
}

// MARK: - Standard Drag Format Constants

let kWLDragFormatUTF8 = "text/plain;charset=UTF-8"
let kWLDragFormatFiles = "text/uri-list"

// MARK: - Nested C++ Unscoped Enum Values

enum WLMessageBoxButtons {
    static let defaultButtons: UInt32 = 0
    static let abortRetryIgnore: UInt32 = 1
    static let cancelTryContinue: UInt32 = 2
    static let ok: UInt32 = 3
    static let okCancel: UInt32 = 4
    static let retryCancel: UInt32 = 5
    static let yesNo: UInt32 = 6
    static let yesNoCancel: UInt32 = 7
}

enum WLMessageBoxIcon {
    static let defaultIcon: UInt32 = 0
    static let information: UInt32 = 1
    static let warning: UInt32 = 2
    static let question: UInt32 = 3
    static let error: UInt32 = 4
}

enum WLMessageBoxResult {
    static let abort: UInt32 = 0
    static let cancel: UInt32 = 1
    static let `continue`: UInt32 = 2
    static let ignore: UInt32 = 3
    static let no: UInt32 = 4
    static let ok: UInt32 = 5
    static let retry: UInt32 = 6
    static let tryAgain: UInt32 = 7
    static let yes: UInt32 = 8
}

enum WLFileDialogMode {
    static let file: UInt32 = 0
    static let folder: UInt32 = 1
}

// MARK: - Private Event Payload

final class WLEventPrivate {
    let nsEvent: NSEvent

    init(nsEvent: NSEvent) {
        self.nsEvent = nsEvent
    }
}

// MARK: - Global Application State

@MainActor
final class AppState {
    static let shared = AppState()

    var eventCallback: wl_EventCallback?
    var slaveMode: Bool = false
    var appDelegate: WLAppDelegate?
    var rootMenu: NSMenu?
    var appMenu: NSMenu?
    var defaultMenuBarHandle: OpaquePointer?
    var appMenuHandle: OpaquePointer?

    var liveWindows: [ObjectIdentifier: WLWindow] = [:]
    var cursorCache: [UInt32: OpaquePointer] = [:]
    var activeClipboardSource: WLPasteboardSource?

    private init() {}

    func dispatchEvent(
        window: OpaquePointer?,
        event: inout wl_Event,
        userData: UnsafeMutableRawPointer?
    ) {
        guard let cb = eventCallback else { return }
        _ = cb(window, &event, userData)
    }

    func reset() {
        liveWindows.removeAll()
        activeClipboardSource = nil
        if let barHandle = defaultMenuBarHandle {
            releaseHandle(barHandle, as: WLMenuBar.self)
            defaultMenuBarHandle = nil
        }
        if let menuHandle = appMenuHandle {
            releaseHandle(menuHandle, as: WLMenu.self)
            appMenuHandle = nil
        }
        appDelegate = nil
        rootMenu = nil
        appMenu = nil
        eventCallback = nil
    }
}
