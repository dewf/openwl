import AppKit
import CoreFoundation
import Foundation

@MainActor
final class WLContentView: NSView, NSDraggingSource {
    weak var parentWindow: WLWindow?
    private var pressedKeyCodes = Set<UInt16>()
    private var trackingAreaRef: NSTrackingArea?
    private var assignedCursor: NSCursor?
    private var containsCursor: Bool = false

    var activeDragSourceMask: NSDragOperation = []
    var lastDragResult: wl_DropEffect = wl_kDropEffectNone

    init(parentWindow: WLWindow) {
        self.parentWindow = parentWindow
        super.init(frame: .zero)

        wantsLayer = true
        layer?.drawsAsynchronously = true

        let options: NSTrackingArea.Options = [
            .activeWhenFirstResponder,
            .inVisibleRect,
            .mouseEnteredAndExited,
            .mouseMoved,
            .enabledDuringMouseDrag,
        ]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layer?.drawsAsynchronously = true
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        // For plugin-mode orphan NSViews (no owning NSWindow), clean up if detached from host
        if let parent = parentWindow, parent.nsWindow == nil, superview == nil, window == nil {
            // Only trigger cleanup if the view was previously attached and is now being torn down
            // (initial creation happens before host attaches it to a superview; host removal triggers this)
            if wasAttachedToHost {
                parent.handleCloseCleanup()
            }
        } else if superview != nil {
            wasAttachedToHost = true
        }
    }

    private var wasAttachedToHost = false

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var isFlipped: Bool { true }

    // MARK: - Keyboard Events

    override func flagsChanged(with theEvent: NSEvent) {
        guard let parent = parentWindow else {
            super.flagsChanged(with: theEvent)
            return
        }

        if let info = KeyMap.shared.codeToKeyInfo[theEvent.keyCode] {
            let isDown: Bool
            if let flag = modifierFlagForKeyCode(theEvent.keyCode) {
                isDown = theEvent.modifierFlags.contains(flag)
            } else {
                isDown = true
            }

            var event = wl_Event()
            event.handled = false
            event.eventType = wl_kEventTypeKey
            event.keyEvent.eventType = isDown ? wl_kKeyEventTypeDown : wl_kKeyEventTypeUp
            event.keyEvent.modifiers = cocoaToWLModifiers(theEvent.modifierFlags)
            event.keyEvent.key = info.key
            event.keyEvent.string = info.cStringPtr
            event.keyEvent.location = info.location

            AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
            if !event.handled {
                super.flagsChanged(with: theEvent)
            }
        } else {
            super.flagsChanged(with: theEvent)
        }
    }

    override func keyDown(with theEvent: NSEvent) {
        if let rootMenu = AppState.shared.rootMenu, rootMenu.performKeyEquivalent(with: theEvent) {
            return
        }
        guard let parent = parentWindow else {
            super.keyDown(with: theEvent)
            return
        }

        let modifiers = cocoaToWLModifiers(theEvent.modifierFlags)
        let info = KeyMap.shared.lookup(event: theEvent)

        var keyDownHandled = false
        if let info {
            var event = wl_Event()
            event.handled = false
            event.eventType = wl_kEventTypeKey
            event.keyEvent.eventType = wl_kKeyEventTypeDown
            event.keyEvent.modifiers = modifiers
            event.keyEvent.key = info.key
            event.keyEvent.string = info.cStringPtr
            event.keyEvent.location = info.location

            AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
            keyDownHandled = event.handled
        }

        var charHandled = false
        let suppressChar = info?.suppressCharEvent ?? false
        if !suppressChar, let chars = theEvent.characters, !chars.isEmpty {
            chars.withCString { cStr in
                var event = wl_Event()
                event.handled = false
                event.eventType = wl_kEventTypeKey
                event.keyEvent.eventType = wl_kKeyEventTypeChar
                event.keyEvent.modifiers = modifiers
                event.keyEvent.key = info?.key ?? wl_kKeyUnknown
                event.keyEvent.location = info?.location ?? wl_kKeyLocationDefault
                event.keyEvent.string = cStr

                AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
                charHandled = event.handled
            }
        }

        if !(keyDownHandled || charHandled) {
            super.keyDown(with: theEvent)
        }

        pressedKeyCodes.insert(theEvent.keyCode)
    }

    override func keyUp(with theEvent: NSEvent) {
        guard pressedKeyCodes.remove(theEvent.keyCode) != nil else {
            // Key press was intercepted by a menu key equivalent; ignore matching keyUp
            return
        }
        guard let parent = parentWindow else { return }

        if let info = KeyMap.shared.lookup(event: theEvent) {
            var event = wl_Event()
            event.handled = false
            event.eventType = wl_kEventTypeKey
            event.keyEvent.eventType = wl_kKeyEventTypeUp
            event.keyEvent.modifiers = cocoaToWLModifiers(theEvent.modifierFlags)
            event.keyEvent.key = info.key
            event.keyEvent.string = info.cStringPtr
            event.keyEvent.location = info.location

            AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
        }
    }

    // MARK: - Mouse Events

    private func dispatchMouseEvent(
        type mouseEventType: wl_MouseEventType,
        button whichButton: wl_MouseButton,
        from theEvent: NSEvent
    ) -> Bool {
        guard let parent = parentWindow else { return false }

        let priv = WLEventPrivate(nsEvent: theEvent)
        return withExtendedLifetime(priv) {
            var event = wl_Event()
            event._private = toUnretainedHandle(priv)
            event.handled = false
            event.eventType = wl_kEventTypeMouse
            event.mouseEvent.eventType = mouseEventType
            event.mouseEvent.button = whichButton

            let point = convert(theEvent.locationInWindow, from: nil)
            event.mouseEvent.x = Int32(point.x)
            event.mouseEvent.y = Int32(point.y)

            if mouseEventType == wl_kMouseEventTypeMouseWheel {
                if abs(theEvent.scrollingDeltaX) > abs(theEvent.scrollingDeltaY) {
                    event.mouseEvent.wheelAxis = wl_kMouseWheelAxisHorizontal
                    event.mouseEvent.wheelDelta = Int32(120.0 * theEvent.scrollingDeltaX)
                } else {
                    event.mouseEvent.wheelAxis = wl_kMouseWheelAxisVertical
                    event.mouseEvent.wheelDelta = Int32(120.0 * theEvent.scrollingDeltaY)
                }
            } else {
                event.mouseEvent.wheelAxis = wl_kMouseWheelAxisNone
                event.mouseEvent.wheelDelta = 0
            }

            event.mouseEvent.modifiers = cocoaToWLModifiers(theEvent.modifierFlags)
            AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
            return event.handled
        }
    }

    override func mouseDown(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseDown, button: wl_kMouseButtonLeft, from: theEvent) {
            super.mouseDown(with: theEvent)
        }
    }

    override func rightMouseDown(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseDown, button: wl_kMouseButtonRight, from: theEvent) {
            super.rightMouseDown(with: theEvent)
        }
    }

    override func otherMouseDown(with theEvent: NSEvent) {
        let button = (theEvent.buttonNumber == 2) ? wl_kMouseButtonMiddle : wl_kMouseButtonOther
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseDown, button: button, from: theEvent) {
            super.otherMouseDown(with: theEvent)
        }
    }

    override func mouseUp(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseUp, button: wl_kMouseButtonLeft, from: theEvent) {
            super.mouseUp(with: theEvent)
        }
    }

    override func rightMouseUp(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseUp, button: wl_kMouseButtonRight, from: theEvent) {
            super.rightMouseUp(with: theEvent)
        }
    }

    override func otherMouseUp(with theEvent: NSEvent) {
        let button = (theEvent.buttonNumber == 2) ? wl_kMouseButtonMiddle : wl_kMouseButtonOther
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseUp, button: button, from: theEvent) {
            super.otherMouseUp(with: theEvent)
        }
    }

    override func mouseEntered(with theEvent: NSEvent) {
        containsCursor = true
        if let assignedCursor {
            assignedCursor.set()
        }
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseEnter, button: wl_kMouseButtonNone, from: theEvent) {
            super.mouseEntered(with: theEvent)
        }
    }

    override func mouseExited(with theEvent: NSEvent) {
        setAssignedCursor(nil)
        containsCursor = false
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseLeave, button: wl_kMouseButtonNone, from: theEvent) {
            super.mouseExited(with: theEvent)
        }
    }

    override func mouseMoved(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseMove, button: wl_kMouseButtonNone, from: theEvent) {
            super.mouseMoved(with: theEvent)
        }
    }

    override func mouseDragged(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseMove, button: wl_kMouseButtonNone, from: theEvent) {
            super.mouseDragged(with: theEvent)
        }
    }

    override func rightMouseDragged(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseMove, button: wl_kMouseButtonNone, from: theEvent) {
            super.rightMouseDragged(with: theEvent)
        }
    }

    override func otherMouseDragged(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseMove, button: wl_kMouseButtonNone, from: theEvent) {
            super.otherMouseDragged(with: theEvent)
        }
    }

    override func scrollWheel(with theEvent: NSEvent) {
        if !dispatchMouseEvent(type: wl_kMouseEventTypeMouseWheel, button: wl_kMouseButtonNone, from: theEvent) {
            super.scrollWheel(with: theEvent)
        }
    }

    // MARK: - Repaint

    override func draw(_ dirtyRect: NSRect) {
        guard let parent = parentWindow,
              let cgContext = NSGraphicsContext.current?.cgContext else {
            return
        }

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeWindowRepaint
        event.repaintEvent.x = Int32(dirtyRect.origin.x)
        event.repaintEvent.y = Int32(dirtyRect.origin.y)
        event.repaintEvent.width = Int32(dirtyRect.size.width)
        event.repaintEvent.height = Int32(dirtyRect.size.height)
        event.repaintEvent.platformContext.context = Unmanaged.passUnretained(cgContext)

        AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
    }

    // MARK: - Cursor

    func setAssignedCursor(_ newCursor: NSCursor?) {
        if assignedCursor !== newCursor {
            assignedCursor = newCursor
            if containsCursor {
                if let newCursor {
                    newCursor.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
        }
    }

    // MARK: - Drop Destination (NSDraggingDestination)

    func enableDrops() {
        registerForDraggedTypes([.string, .fileURL, .URL])
    }

    func disableDrops() {
        unregisterDraggedTypes()
    }

    private func handleDropCommon(_ sender: any NSDraggingInfo, dropEventType: wl_DropEventType) -> NSDragOperation {
        guard let parent = parentWindow else { return [] }

        let sourceDragMask = sender.draggingSourceOperationMask
        let allowedEffectMask = cocoaToWLDropEffectMulti(sourceDragMask)

        let defaultDragOperation: wl_DropEffect
        if (allowedEffectMask & wl_kDropEffectMove.rawValue) != 0 {
            defaultDragOperation = wl_kDropEffectMove
        } else if (allowedEffectMask & wl_kDropEffectCopy.rawValue) != 0 {
            defaultDragOperation = wl_kDropEffectCopy
        } else if (allowedEffectMask & wl_kDropEffectLink.rawValue) != 0 {
            defaultDragOperation = wl_kDropEffectLink
        } else if (allowedEffectMask & wl_kDropEffectOther.rawValue) != 0 {
            defaultDragOperation = wl_kDropEffectOther
        } else {
            defaultDragOperation = wl_kDropEffectNone
        }

        let dropData = WLDropData(pasteboard: sender.draggingPasteboard)
        let location = convert(sender.draggingLocation, from: nil)

        return withExtendedLifetime(dropData) {
            var event = wl_Event()
            event.handled = false
            event.eventType = wl_kEventTypeDrop
            event.dropEvent.eventType = dropEventType
            event.dropEvent.x = Int32(location.x)
            event.dropEvent.y = Int32(location.y)
            event.dropEvent.modifiers = cocoaToWLModifiers(NSEvent.modifierFlags)
            event.dropEvent.allowedEffectMask = allowedEffectMask
            event.dropEvent.defaultModifierAction = defaultDragOperation
            event.dropEvent.data = toUnretainedHandle(dropData)

            AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)

            if event.handled {
                return wlToCocoaDropEffectSingle(event.dropEvent.allowedEffectMask)
            }
            return []
        }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        handleDropCommon(sender, dropEventType: wl_kDropEventTypeFeedback)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        handleDropCommon(sender, dropEventType: wl_kDropEventTypeFeedback)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        guard let parent = parentWindow else { return }

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeDrop
        event.dropEvent.eventType = wl_kDropEventTypeLeave
        event.dropEvent.data = nil

        AppState.shared.dispatchEvent(window: parent.handle, event: &event, userData: parent.userData)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        _ = handleDropCommon(sender, dropEventType: wl_kDropEventTypeDrop)
        return true
    }

    // MARK: - Dragging Source (NSDraggingSource)

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        activeDragSourceMask
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {}

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        lastDragResult = cocoaToWLDropEffectSingle(operation)
        CFRunLoopStop(RunLoop.current.getCFRunLoop())
    }
}
