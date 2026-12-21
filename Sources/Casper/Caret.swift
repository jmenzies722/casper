import AppKit

/// Finds where the text cursor is. Reads its position, never the text around it.
enum Caret {
    /// Off the main thread, because a busy app can be slow to answer.
    static func find(in pid: pid_t) async -> CGRect? {
        await Task.detached(priority: .userInitiated) { locate(pid) }.value
    }

    private static func locate(_ pid: pid_t) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let f = get(app, kAXFocusedUIElementAttribute), CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        let el = f as! AXUIElement
        AXUIElementSetMessagingTimeout(el, 0.1)
        let role = get(el, kAXRoleAttribute) as? String ?? ""
        guard ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField", "AXWebArea"].contains(role) else { return nil }
        for (range, bounds) in [("AXSelectedTextRange", "AXBoundsForRange"), ("AXSelectedTextMarkerRange", "AXBoundsForTextMarkerRange")] {
            guard let r = get(el, range) else { continue }
            var v: CFTypeRef?
            // Apps with nothing to report answer with an empty box in the corner.
            if AXUIElementCopyParameterizedAttributeValue(el, bounds as CFString, r, &v) == .success, let b = rect(v), b.height > 4, b.height < 200, b.width < 1500 { return flip(b) }
        }
        // An empty text box often has no cursor position. Sit above the box itself.
        if role != "AXWebArea", let b = rect(get(el, "AXFrame")), b.height > 4, b.height < 240 { return flip(b) }
        return nil
    }

    private static func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
    }
    private static func rect(_ v: CFTypeRef?) -> CGRect? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CGRect.zero
        return AXValueGetValue(v as! AXValue, .cgRect, &r) ? r : nil
    }
    /// Accessibility counts down from the top of the main screen. AppKit counts up from its bottom.
    private static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: CGDisplayBounds(CGMainDisplayID()).height - r.maxY, width: r.width, height: r.height)
    }
}
