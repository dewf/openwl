import AppKit
import Foundation

// MARK: - Platform & Application Lifecycle

@_cdecl("wl_GetPlatform")
public func wl_GetPlatform_impl() -> UInt32 {
    wl_kPlatformMac.rawValue
}

@MainActor
@_cdecl("wl_Init")
public func wl_Init_impl(
    _ callback: wl_EventCallback?,
    _ options: UnsafeMutablePointer<wl_PlatformOptions>?
) -> Int32 {
    let state = AppState.shared
    _ = KeyMap.shared
    state.eventCallback = callback

    let slaveMode = options?.pointee.pluginSlaveMode ?? false
    state.slaveMode = slaveMode

    if !slaveMode {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.regular)
        }

        let delegate = WLAppDelegate()
        state.appDelegate = delegate
        app.delegate = delegate

        let rootMenu = NSMenu()
        let appMenuItem = rootMenu.addItem(withTitle: "APPMENU", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        state.rootMenu = rootMenu
        state.appMenu = appMenu
        app.mainMenu = rootMenu
    }
    return 0
}

@MainActor
@_cdecl("wl_Runloop")
public func wl_Runloop_impl() -> Int32 {
    NSApplication.shared.run()
    return 0
}

@MainActor
@_cdecl("wl_ExitRunloop")
public func wl_ExitRunloop_impl() {
    let app = NSApplication.shared
    app.stop(nil)
    // Post a synthetic event so NSApplication.run() wakes immediately if idle
    if let wakeEvent = NSEvent.otherEvent(
        with: .applicationDefined,
        location: .zero,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        subtype: 0,
        data1: 0,
        data2: 0
    ) {
        app.postEvent(wakeEvent, atStart: true)
    }
}

@MainActor
@_cdecl("wl_Shutdown")
public func wl_Shutdown_impl() {
    AppState.shared.reset()
}

// MARK: - Window API

@MainActor
private func applyWindowSizeConstraints(_ nsWindow: NSWindow, props: wl_WindowProperties) {
    var minSize = NSSize(width: CGFloat(Float.leastNormalMagnitude), height: CGFloat(Float.leastNormalMagnitude))
    var maxSize = NSSize(width: CGFloat(Float.greatestFiniteMagnitude), height: CGFloat(Float.greatestFiniteMagnitude))

    let used = props.usedFields
    if (used & wl_kWindowPropMinWidth.rawValue) != 0 {
        minSize.width = CGFloat(props.minWidth)
    }
    if (used & wl_kWindowPropMinHeight.rawValue) != 0 {
        minSize.height = CGFloat(props.minHeight)
    }
    if (used & wl_kWindowPropMaxWidth.rawValue) != 0 {
        maxSize.width = CGFloat(props.maxWidth)
    }
    if (used & wl_kWindowPropMaxHeight.rawValue) != 0 {
        maxSize.height = CGFloat(props.maxHeight)
    }
    nsWindow.contentMinSize = minSize
    nsWindow.contentMaxSize = maxSize
}

@MainActor
private func createNormalWindow(
    width: Int32,
    height: Int32,
    title: UnsafePointer<CChar>?,
    userData: UnsafeMutableRawPointer?,
    props: UnsafeMutablePointer<wl_WindowProperties>?
) -> OpaquePointer {
    let frame = NSRect(x: 300, y: 300, width: CGFloat(width), height: CGFloat(height))

    let isBorderless: Bool
    if let p = props?.pointee,
       (p.usedFields & wl_kWindowPropStyle.rawValue) != 0,
       p.style == wl_kWindowStyleFrameless {
        isBorderless = true
    } else {
        isBorderless = false
    }

    let styleMask: NSWindow.StyleMask = isBorderless
        ? [.borderless]
        : [.titled, .closable, .miniaturizable, .resizable]

    let nsWindow = WLCustomWindow(
        contentRect: frame,
        styleMask: styleMask,
        backing: .buffered,
        defer: false
    )
    nsWindow.isReleasedWhenClosed = false

    if isBorderless {
        nsWindow.level = .floating
        nsWindow.collectionBehavior = [.fullScreenAuxiliary]
    }

    let windowObj = WLWindow(width: width, height: height, userData: userData)
    windowObj.nsWindow = nsWindow
    nsWindow.delegate = windowObj

    if let title {
        nsWindow.title = String(cString: title)
    }

    let contentView = WLContentView(parentWindow: windowObj)
    windowObj.contentView = contentView
    nsWindow.contentView = contentView

    if let props {
        applyWindowSizeConstraints(nsWindow, props: props.pointee)
    }

    AppState.shared.liveWindows[ObjectIdentifier(windowObj)] = windowObj
    return windowObj.handle
}

@MainActor
private func createPluginViewWindow(
    width: Int32,
    height: Int32,
    userData: UnsafeMutableRawPointer?,
    props: UnsafeMutablePointer<wl_WindowProperties>
) -> OpaquePointer {
    let windowObj = WLWindow(width: width, height: height, userData: userData)
    windowObj.nsWindow = nil

    let contentView = WLContentView(parentWindow: windowObj)
    windowObj.contentView = contentView

    contentView.autoresizingMask = [
        .width, .height, .minXMargin, .maxXMargin, .minYMargin, .maxYMargin,
    ]
    contentView.frame = NSRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    contentView.postsFrameChangedNotifications = true

    NotificationCenter.default.addObserver(
        windowObj,
        selector: #selector(WLWindow.windowDidResize(_:)),
        name: NSView.frameDidChangeNotification,
        object: contentView
    )

    props.pointee.outParams.nsView = Unmanaged.passUnretained(contentView).toOpaque()
    AppState.shared.liveWindows[ObjectIdentifier(windowObj)] = windowObj
    return windowObj.handle
}

@MainActor
@_cdecl("wl_WindowCreate")
public func wl_WindowCreate_impl(
    _ width: Int32,
    _ height: Int32,
    _ title: UnsafePointer<CChar>?,
    _ userData: UnsafeMutableRawPointer?,
    _ props: UnsafeMutablePointer<wl_WindowProperties>?
) -> OpaquePointer? {
    if let props,
       (props.pointee.usedFields & wl_kWindowPropStyle.rawValue) != 0,
       props.pointee.style == wl_kWindowStylePluginWindow {
        return createPluginViewWindow(width: width, height: height, userData: userData, props: props)
    }
    return createNormalWindow(width: width, height: height, title: title, userData: userData, props: props)
}

@MainActor
@_cdecl("wl_WindowDestroy")
public func wl_WindowDestroy_impl(_ window: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    if let nsWin = winObj.nsWindow {
        nsWin.close()
    } else {
        winObj.handleCloseCleanup()
    }
}

@MainActor
@_cdecl("wl_WindowShow")
public func wl_WindowShow_impl(_ window: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    guard let nsWin = winObj.nsWindow else { return }
    // Synthesize initial resize notification so clients receive window dimensions before first repaint
    NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: nsWin)
    nsWin.makeKeyAndOrderFront(NSApp)
}

@MainActor
@_cdecl("wl_WindowShowRelative")
public func wl_WindowShowRelative_impl(
    _ window: OpaquePointer?,
    _ relativeTo: OpaquePointer?,
    _ x: Int32,
    _ y: Int32,
    _ newWidth: Int32,
    _ newHeight: Int32
) {
    guard let window, let relativeTo else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    let relObj = fromUnretainedHandle(relativeTo, as: WLWindow.self)
    guard let nsWin = winObj.nsWindow else { return }

    if newWidth > 0 && newHeight > 0 {
        nsWin.setContentSize(NSSize(width: CGFloat(newWidth), height: CGFloat(newHeight)))
    }

    let newOrigin = relObj.pointToScreen(NSPoint(x: CGFloat(x), y: CGFloat(y)))
    nsWin.setFrameTopLeftPoint(newOrigin)
    nsWin.makeKeyAndOrderFront(NSApp)
}

@MainActor
@_cdecl("wl_WindowShowModal")
public func wl_WindowShowModal_impl(_ window: OpaquePointer?, _ parent: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    guard let nsWin = winObj.nsWindow else { return }

    if let parent,
       case let parentObj = fromUnretainedHandle(parent, as: WLWindow.self),
       let parentNSWin = parentObj.nsWindow {
        winObj.sheetModalParent = parentObj
        parentNSWin.beginSheet(nsWin) { _ in
            NSApp.stopModal(withCode: .OK)
        }
        _ = NSApp.runModal(for: parentNSWin)
    } else {
        NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: nsWin)
        nsWin.makeKeyAndOrderFront(NSApp)
        _ = NSApp.runModal(for: nsWin)
    }
}

@MainActor
@_cdecl("wl_WindowEndModal")
public func wl_WindowEndModal_impl(_ window: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    if let parentObj = winObj.sheetModalParent,
       let parentNSWin = parentObj.nsWindow,
       let nsWin = winObj.nsWindow {
        winObj.sheetModalParent = nil
        parentNSWin.endSheet(nsWin)
    } else {
        NSApp.stopModal(withCode: .OK)
    }
}

@MainActor
@_cdecl("wl_WindowHide")
public func wl_WindowHide_impl(_ window: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    winObj.nsWindow?.orderOut(nil)
}

@MainActor
@_cdecl("wl_WindowInvalidate")
public func wl_WindowInvalidate_impl(
    _ window: OpaquePointer?,
    _ x: Int32,
    _ y: Int32,
    _ width: Int32,
    _ height: Int32
) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    guard let cv = winObj.contentView else { return }
    if width > 0 && height > 0 {
        cv.setNeedsDisplay(NSRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height)))
    } else {
        cv.needsDisplay = true
    }
}

@MainActor
@_cdecl("wl_WindowSetTitle")
public func wl_WindowSetTitle_impl(_ window: OpaquePointer?, _ title: UnsafePointer<CChar>?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    winObj.nsWindow?.title = title.map { String(cString: $0) } ?? ""
}

@_cdecl("wl_WindowGetOSHandle")
public func wl_WindowGetOSHandle_impl(_ window: OpaquePointer?) -> Int {
    guard let window else { return 0 }
    return Int(bitPattern: window)
}

@MainActor
@_cdecl("wl_WindowSetFocus")
public func wl_WindowSetFocus_impl(_ window: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    if let nsWin = winObj.nsWindow {
        nsWin.makeKeyAndOrderFront(NSApp)
        if let cv = winObj.contentView {
            nsWin.makeFirstResponder(cv)
        }
    }
}

@_cdecl("wl_MouseGrab")
public func wl_MouseGrab_impl(_ window: OpaquePointer?) {
    // Automatic mouse capture during button drags is standard behavior in AppKit
}

@_cdecl("wl_MouseUngrab")
public func wl_MouseUngrab_impl() {
    // No-op on macOS
}

// MARK: - Cursor API

@MainActor
@_cdecl("wl_CursorCreate")
public func wl_CursorCreate_impl(_ styleRaw: UInt32) -> OpaquePointer? {
    if let cached = AppState.shared.cursorCache[styleRaw] {
        return cached
    }
    let style = wl_CursorStyle(rawValue: styleRaw)
    guard let nsCursor = WLCursor.resolve(style: style) else {
        return nil
    }
    let handle = toRetainedHandle(WLCursor(nsCursor: nsCursor))
    AppState.shared.cursorCache[styleRaw] = handle
    return handle
}

@MainActor
@_cdecl("wl_WindowSetCursor")
public func wl_WindowSetCursor_impl(_ window: OpaquePointer?, _ cursor: OpaquePointer?) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    let nsCursor = cursor.map { fromUnretainedHandle($0, as: WLCursor.self).nsCursor }
    winObj.contentView?.setAssignedCursor(nsCursor)
}

// MARK: - Timer API

@MainActor
@_cdecl("wl_TimerCreate")
public func wl_TimerCreate_impl(_ msTimeout: UInt32, _ userData: UnsafeMutableRawPointer?) -> OpaquePointer? {
    let timer = WLTimer(msTimeout: msTimeout, userData: userData)
    return toRetainedHandle(timer)
}

@MainActor
@_cdecl("wl_TimerDestroy")
public func wl_TimerDestroy_impl(_ timer: OpaquePointer?) {
    guard let timer else { return }
    let timerObj = releaseHandle(timer, as: WLTimer.self)
    timerObj.stop()
}

// MARK: - Action & Menu API

@MainActor
@_cdecl("wl_IconLoadFromFile")
public func wl_IconLoadFromFile_impl(_ filename: UnsafePointer<CChar>?, _ sizeToWidth: Int32) -> OpaquePointer? {
    guard let filename else { return nil }
    guard let icon = WLIcon.loadFromFile(String(cString: filename), sizeToWidth: Int(sizeToWidth)) else {
        return nil
    }
    return toRetainedHandle(icon)
}

@_cdecl("wl_AccelCreate")
public func wl_AccelCreate_impl(_ keyRaw: UInt32, _ modifiers: UInt32) -> OpaquePointer? {
    let accel = WLAccelerator(key: wl_KeyEnum(rawValue: keyRaw), modifiers: modifiers)
    return toRetainedHandle(accel)
}

@MainActor
@_cdecl("wl_ActionCreate")
public func wl_ActionCreate_impl(
    _ id: Int32,
    _ label: UnsafePointer<CChar>?,
    _ icon: OpaquePointer?,
    _ accel: OpaquePointer?
) -> OpaquePointer? {
    let labelStr = label.map { String(cString: $0) } ?? ""
    let iconObj = icon.map { fromUnretainedHandle($0, as: WLIcon.self) }
    let accelObj = accel.map { fromUnretainedHandle($0, as: WLAccelerator.self) }
    let action = WLAction(id: id, rawLabel: labelStr, icon: iconObj, accel: accelObj)
    return toRetainedHandle(action)
}

@MainActor
@_cdecl("wl_MenuCreate")
public func wl_MenuCreate_impl() -> OpaquePointer? {
    toRetainedHandle(WLMenu())
}

@MainActor
@_cdecl("wl_MenuAddAction")
public func wl_MenuAddAction_impl(_ menu: OpaquePointer?, _ action: OpaquePointer?) -> OpaquePointer? {
    guard let menu, let action else { return nil }
    let menuObj = fromUnretainedHandle(menu, as: WLMenu.self)
    let actionObj = fromUnretainedHandle(action, as: WLAction.self)
    let itemObj = menuObj.addAction(actionObj)
    return toRetainedHandle(itemObj)
}

@MainActor
@_cdecl("wl_MenuAddSubmenu")
public func wl_MenuAddSubmenu_impl(
    _ menu: OpaquePointer?,
    _ label: UnsafePointer<CChar>?,
    _ sub: OpaquePointer?
) -> OpaquePointer? {
    guard let menu, let sub else { return nil }
    let parentMenu = fromUnretainedHandle(menu, as: WLMenu.self)
    let childMenu = fromUnretainedHandle(sub, as: WLMenu.self)
    let labelStr = label.map { String(cString: $0) } ?? ""
    let itemObj = WLMenu.addSubmenuCommon(parent: parentMenu.menu, rawLabel: labelStr, child: childMenu.menu)
    return toRetainedHandle(itemObj)
}

@MainActor
@_cdecl("wl_MenuAddSeparator")
public func wl_MenuAddSeparator_impl(_ menu: OpaquePointer?) {
    guard let menu else { return }
    let menuObj = fromUnretainedHandle(menu, as: WLMenu.self)
    menuObj.menu.addItem(.separator())
}

@MainActor
@_cdecl("wl_MenuBarAddMenu")
public func wl_MenuBarAddMenu_impl(
    _ menuBar: OpaquePointer?,
    _ label: UnsafePointer<CChar>?,
    _ menu: OpaquePointer?
) {
    guard let menuBar, let menu else { return }
    let barObj = fromUnretainedHandle(menuBar, as: WLMenuBar.self)
    let menuObj = fromUnretainedHandle(menu, as: WLMenu.self)
    let labelStr = label.map { String(cString: $0) } ?? ""
    _ = WLMenu.addSubmenuCommon(parent: barObj.menuBar, rawLabel: labelStr, child: menuObj.menu)
}

@MainActor
@_cdecl("wl_WindowShowContextMenu")
public func wl_WindowShowContextMenu_impl(
    _ window: OpaquePointer?,
    _ x: Int32,
    _ y: Int32,
    _ menu: OpaquePointer?,
    _ fromEvent: UnsafeMutablePointer<wl_Event>?
) {
    guard let window, let menu else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    let menuObj = fromUnretainedHandle(menu, as: WLMenu.self)
    guard let cv = winObj.contentView else { return }

    if let privRef = fromEvent?.pointee._private {
        let priv = fromUnretainedHandle(privRef, as: WLEventPrivate.self)
        NSMenu.popUpContextMenu(menuObj.menu, with: priv.nsEvent, for: cv)
    } else {
        menuObj.menu.popUp(positioning: nil, at: NSPoint(x: CGFloat(x), y: CGFloat(y)), in: cv)
    }
}

@MainActor
@_cdecl("wl_MenuBarGetDefault")
public func wl_MenuBarGetDefault_impl() -> OpaquePointer? {
    if let existing = AppState.shared.defaultMenuBarHandle {
        return existing
    }
    guard let rootMenu = AppState.shared.rootMenu else { return nil }
    let handle = toRetainedHandle(WLMenuBar(menuBar: rootMenu))
    AppState.shared.defaultMenuBarHandle = handle
    return handle
}

@MainActor
@_cdecl("wl_GetApplicationMenu")
public func wl_GetApplicationMenu_impl() -> OpaquePointer? {
    if let existing = AppState.shared.appMenuHandle {
        return existing
    }
    guard let appMenu = AppState.shared.appMenu else { return nil }
    let handle = toRetainedHandle(WLMenu(menu: appMenu))
    AppState.shared.appMenuHandle = handle
    return handle
}

// MARK: - Drag & Drop API

@MainActor
@_cdecl("wl_WindowEnableDrops")
public func wl_WindowEnableDrops_impl(_ window: OpaquePointer?, _ enabled: Bool) {
    guard let window else { return }
    let winObj = fromUnretainedHandle(window, as: WLWindow.self)
    if enabled {
        winObj.contentView?.enableDrops()
    } else {
        winObj.contentView?.disableDrops()
    }
}

@MainActor
@_cdecl("wl_DropHasFormat")
public func wl_DropHasFormat_impl(
    _ dropData: OpaquePointer?,
    _ dropFormatMIME: UnsafePointer<CChar>?
) -> Bool {
    guard let dropData, let dropFormatMIME else { return false }
    let dropObj = fromUnretainedHandle(dropData, as: WLDropData.self)
    return dropObj.hasFormat(String(cString: dropFormatMIME))
}

@MainActor
@_cdecl("wl_DropGetFormat")
public func wl_DropGetFormat_impl(
    _ dropData: OpaquePointer?,
    _ dropFormatMIME: UnsafePointer<CChar>?,
    _ outData: UnsafeMutablePointer<UnsafeRawPointer?>?,
    _ outSize: UnsafeMutablePointer<Int>?
) -> Bool {
    guard let dropData, let dropFormatMIME, let outData, let outSize else {
        outData?.pointee = nil
        outSize?.pointee = 0
        return false
    }
    let dropObj = fromUnretainedHandle(dropData, as: WLDropData.self)
    return dropObj.getFormat(String(cString: dropFormatMIME), outData: outData, outSize: outSize)
}

@MainActor
@_cdecl("wl_DropGetFiles")
public func wl_DropGetFiles_impl(
    _ dropData: OpaquePointer?,
    _ outFiles: UnsafeMutablePointer<UnsafePointer<wl_Files>?>?
) -> Bool {
    guard let dropData, let outFiles else {
        outFiles?.pointee = nil
        return false
    }
    let dropObj = fromUnretainedHandle(dropData, as: WLDropData.self)
    return dropObj.getFiles(outFiles: outFiles)
}

@MainActor
@_cdecl("wl_DragDataCreate")
public func wl_DragDataCreate_impl(_ forWindow: OpaquePointer?) -> OpaquePointer? {
    let winObj = forWindow.map { fromUnretainedHandle($0, as: WLWindow.self) }
    return toRetainedHandle(WLDragData(window: winObj))
}

@MainActor
@_cdecl("wl_DragDataRelease")
public func wl_DragDataRelease_impl(_ dragData: UnsafeMutablePointer<OpaquePointer?>?) {
    guard let dragData, let ptr = dragData.pointee else { return }
    _ = releaseHandle(ptr, as: WLDragData.self)
    dragData.pointee = nil
}

@MainActor
@_cdecl("wl_DragAddFormat")
public func wl_DragAddFormat_impl(_ dragData: OpaquePointer?, _ dragFormatMIME: UnsafePointer<CChar>?) {
    guard let dragData, let dragFormatMIME else { return }
    let dragObj = fromUnretainedHandle(dragData, as: WLDragData.self)
    dragObj.addFormat(String(cString: dragFormatMIME))
}

@MainActor
@_cdecl("wl_DragExec")
public func wl_DragExec_impl(
    _ dragData: OpaquePointer?,
    _ dropActionsMask: UInt32,
    _ fromEvent: UnsafeMutablePointer<wl_Event>?
) -> UInt32 {
    guard let dragData, let fromEvent, let privRef = fromEvent.pointee._private else {
        return wl_kDropEffectNone.rawValue
    }

    let dragObj = fromUnretainedHandle(dragData, as: WLDragData.self)
    guard let contentView = dragObj.window?.contentView else {
        return wl_kDropEffectNone.rawValue
    }

    let priv = fromUnretainedHandle(privRef, as: WLEventPrivate.self)

    let dragImage: NSImage
    if let path = WLIcon.resolveResourcePath("_icons/file.png"),
       let loaded = NSImage(contentsOfFile: path) {
        dragImage = loaded
    } else {
        dragImage = NSWorkspace.shared.icon(for: .data)
    }

    let x = CGFloat(fromEvent.pointee.mouseEvent.x)
    let y = CGFloat(fromEvent.pointee.mouseEvent.y)

    contentView.activeDragSourceMask = wlToCocoaDropEffectMulti(dropActionsMask)
    contentView.lastDragResult = wl_kDropEffectNone

    let sourceWriter = WLPasteboardSource(dragData: dragObj)
    let draggingItem = NSDraggingItem(pasteboardWriter: sourceWriter)
    draggingItem.setDraggingFrame(NSRect(x: x, y: y, width: 100, height: 100), contents: dragImage)

    return withExtendedLifetime(sourceWriter) {
        _ = contentView.beginDraggingSession(
            with: [draggingItem],
            event: priv.nsEvent,
            source: contentView
        )
        // Block in event-tracking runloop mode until draggingSession(_:endedAt:operation:) calls CFRunLoopStop
        _ = RunLoop.current.run(mode: .eventTracking, before: .distantFuture)
        return contentView.lastDragResult.rawValue
    }
}

@_cdecl("wl_DragRenderUTF8")
public func wl_DragRenderUTF8_impl(_ payload: OpaquePointer?, _ text: UnsafePointer<CChar>?) {
    guard let payload, let text else { return }
    let payloadObj = fromUnretainedHandle(payload, as: WLRenderPayload.self)
    payloadObj.plistObject = String(cString: text) as NSString
}

@_cdecl("wl_DragRenderFiles")
public func wl_DragRenderFiles_impl(_ payload: OpaquePointer?, _ files: UnsafePointer<wl_Files>?) {
    guard let payload, let files else { return }
    let payloadObj = fromUnretainedHandle(payload, as: WLRenderPayload.self)
    let count = Int(files.pointee.numFiles)
    guard count > 0, let names = files.pointee.filenames, let first = names[0] else { return }
    let fileURL = URL(fileURLWithPath: String(cString: first))
    payloadObj.plistObject = fileURL.dataRepresentation as NSData
}

@_cdecl("wl_DragRenderFormat")
public func wl_DragRenderFormat_impl(
    _ payload: OpaquePointer?,
    _ formatMIME: UnsafePointer<CChar>?,
    _ data: UnsafeRawPointer?,
    _ dataSize: Int
) {
    guard let payload, let data, dataSize >= 0 else { return }
    let payloadObj = fromUnretainedHandle(payload, as: WLRenderPayload.self)
    payloadObj.plistObject = NSData(bytes: data, length: dataSize)
}

// MARK: - Clipboard API

@MainActor
@_cdecl("wl_ClipboardGet")
public func wl_ClipboardGet_impl() -> OpaquePointer? {
    let dropData = WLDropData(pasteboard: NSPasteboard(name: .general))
    return toRetainedHandle(dropData)
}

@MainActor
@_cdecl("wl_ClipboardSet")
public func wl_ClipboardSet_impl(_ dragData: OpaquePointer?) {
    guard let dragData else { return }
    let dragObj = fromUnretainedHandle(dragData, as: WLDragData.self)
    let pasteboard = NSPasteboard(name: .general)
    pasteboard.clearContents()

    let sourceWriter = WLPasteboardSource(dragData: dragObj)
    AppState.shared.activeClipboardSource = sourceWriter
    pasteboard.writeObjects([sourceWriter])
}

@MainActor
@_cdecl("wl_ClipboardRelease")
public func wl_ClipboardRelease_impl(_ dropData: OpaquePointer?) {
    guard let dropData else { return }
    _ = releaseHandle(dropData, as: WLDropData.self)
}

@MainActor
@_cdecl("wl_ClipboardFlush")
public func wl_ClipboardFlush_impl() {
    // Materialize any promised clipboard items before application exit
    guard let source = AppState.shared.activeClipboardSource else { return }
    let pasteboard = NSPasteboard(name: .general)
    let types = source.writableTypes(for: pasteboard)
    for pbType in types {
        if let value = source.pasteboardPropertyList(forType: pbType) {
            if let str = value as? String {
                pasteboard.setString(str, forType: pbType)
            } else if let data = value as? Data {
                pasteboard.setData(data, forType: pbType)
            } else {
                pasteboard.setPropertyList(value, forType: pbType)
            }
        }
    }
    AppState.shared.activeClipboardSource = nil
}

// MARK: - Dialogs API

@MainActor
@_cdecl("wl_FileOpenDialog")
public func wl_FileOpenDialog_impl(
    _ opts: UnsafeMutablePointer<wl_FileDialogOpts>?,
    _ results: UnsafeMutablePointer<UnsafeMutablePointer<wl_FileResults>?>?
) -> Bool {
    guard let opts, let results else { return false }
    return runFileDialogCommon(panel: NSOpenPanel(), opts: opts, results: results, isSave: false)
}

@MainActor
@_cdecl("wl_FileSaveDialog")
public func wl_FileSaveDialog_impl(
    _ opts: UnsafeMutablePointer<wl_FileDialogOpts>?,
    _ results: UnsafeMutablePointer<UnsafeMutablePointer<wl_FileResults>?>?
) -> Bool {
    guard let opts, let results else { return false }
    return runFileDialogCommon(panel: NSSavePanel(), opts: opts, results: results, isSave: true)
}

@_cdecl("wl_FileResultsFree")
public func wl_FileResultsFree_impl(
    _ results: UnsafeMutablePointer<UnsafeMutablePointer<wl_FileResults>?>?
) {
    guard let results else { return }
    freeFileResults(results)
}

@MainActor
@_cdecl("wl_MessageBox")
public func wl_MessageBox_impl(
    _ window: OpaquePointer?,
    _ params: UnsafeMutablePointer<wl_MessageBoxParams>?
) -> UInt32 {
    guard let params else { return WLMessageBoxResult.cancel }
    return runMessageBox(window: window, params: params)
}

// MARK: - Misc & Threading API

@_cdecl("wl_ExecuteOnMainThread")
public func wl_ExecuteOnMainThread_impl(
    _ callback: wl_VoidCallback?,
    _ data: UnsafeMutableRawPointer?
) {
    guard let callback else { return }
    if Thread.isMainThread {
        callback(data)
    } else {
        let executor = MainThreadExecutor(callback: callback, param: data)
        executor.performSelector(
            onMainThread: #selector(MainThreadExecutor.executeCallback),
            with: nil,
            waitUntilDone: true
        )
    }
}

@_cdecl("wl_Sleep")
public func wl_Sleep_impl(_ millis: UInt32) {
    Thread.sleep(forTimeInterval: Double(millis) / 1000.0)
}

@_cdecl("wl_SystemMillis")
public func wl_SystemMillis_impl() -> Int {
    Int(monotonicNanoseconds() / 1_000_000)
}
