import AppKit
import ApplicationServices
import ScreenCaptureKit

/// Brings one window to the front.
///
/// Scroll events go to whatever is under the pointer, so a scroll capture of a
/// covered window scrolled the window on top of it instead.
@MainActor
enum WindowRaiser {

    static func raise(_ window: SCWindow) async {
        guard let pid = window.owningApplication?.processID else { return }
        if let element = axWindow(pid: pid, frame: window.frame) {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        // Time for the window server to reorder and for the app to redraw.
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    /// The accessibility element at `frame`.  Both APIs measure from the top left.
    private static func axWindow(pid: pid_t, frame: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        return windows.first { element in
            guard let origin = point(element, kAXPositionAttribute),
                  let size = size(element, kAXSizeAttribute) else { return false }
            return abs(origin.x - frame.minX) < 2 && abs(origin.y - frame.minY) < 2
                && abs(size.width - frame.width) < 2 && abs(size.height - frame.height) < 2
        }
    }

    private static func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXValue.self)
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var result = CGPoint.zero
        guard let value = axValue(element, attribute),
              AXValueGetValue(value, .cgPoint, &result) else { return nil }
        return result
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var result = CGSize.zero
        guard let value = axValue(element, attribute),
              AXValueGetValue(value, .cgSize, &result) else { return nil }
        return result
    }
}
