// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Shows the built-in macOS volume overlay through the private OSD framework
/// (the same approach MonitorControl uses). Private API: it may change or stop
/// working in a future macOS, in which case `show` returns false.
enum SystemOSD {
    private typealias ShowFn = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32, UInt32,
                                                UInt32, UInt32, Bool) -> Void
    private static let speakerImage: Int64 = 3
    private static let mutedImage: Int64 = 4

    private static let entry: (AnyObject, Selector, ShowFn)? = {
        guard dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_NOW) != nil,
              let cls = NSClassFromString("OSDManager") as? NSObject.Type,
              cls.responds(to: NSSelectorFromString("sharedManager")),
              let mgr = cls.perform(NSSelectorFromString("sharedManager"))?.takeUnretainedValue() as? NSObject
        else { return nil }
        let sel = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
        guard mgr.responds(to: sel) else { return nil }
        return (mgr, sel, unsafeBitCast(mgr.method(for: sel), to: ShowFn.self))
    }()

    @discardableResult
    static func show(position: Int, total: Int, muted: Bool) -> Bool {
        guard let (mgr, sel, fn) = entry else { return false }
        let display = (NSScreen.main?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
        fn(mgr, sel, muted || position == 0 ? mutedImage : speakerImage, display, 0x1f4, 1000,
           UInt32(muted ? 0 : position), UInt32(total), false)
        return true
    }
}
