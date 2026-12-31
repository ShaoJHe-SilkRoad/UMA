import AppKit
import ClaudeBrowserBridgeProtocol
import ClaudeSafariHostIPC
import CoreGraphics

/// On macOS 27.2 Safari was seen not to load a tab opened behind others in a
/// window that is on another desktop or minimized, so a Usage tab opened there
/// never reported back. Before each read AUV checks whether Safari has a window
/// on the current desktop; when it has none, the read gets a window of its own,
/// which goes straight into the Dock: no read puts a page in front of the person.
enum SafariWindowVisibility {
    static let bundleIdentifier = "com.apple.Safari"

    /// A window smaller than this is a panel or a popover, not a browser window.
    private static let minimumWindowSize = CGSize(width: 200, height: 150)

    /// `nil` when Safari is not running. A failed window query counts as
    /// visible, which keeps the read in Safari's existing window as before.
    static func hasWindowOnCurrentDesktop() -> Bool? {
        let processes = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                .map(\.processIdentifier)
        )
        guard !processes.isEmpty else { return nil }
        // On-screen windows are those on the current desktop, including ones
        // covered by other apps; minimized windows and other desktops are left
        // out. Owner, layer and bounds need no Screen Recording permission.
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return true }
        return containsBrowserWindow(windows, ownedBy: processes)
    }

    static func containsBrowserWindow(
        _ windows: [[String: Any]],
        ownedBy processes: Set<pid_t>
    ) -> Bool {
        windows.contains { info in
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                  processes.contains(owner),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo)
            else { return false }
            return bounds.width >= minimumWindowSize.width
                && bounds.height >= minimumWindowSize.height
        }
    }

    static func placement(
        hasWindowOnCurrentDesktop: Bool?
    ) -> ClaudeSafariHostIPCProviderPlacement {
        hasWindowOnCurrentDesktop == false ? .temporaryWindow : .existingWindow
    }
}

/// Where each read opens its Usage page. Normally that follows
/// `SafariWindowVisibility`. Two things can go wrong, and nothing but a finished
/// read tells: Safari can suspend a tab behind others in a window on screen (on
/// Nov 15 2026, in 17 of 52 reads), and whether it runs a page in the Dock is
/// Safari's to decide. So the next read of a site whose page went silent or
/// never came, normally the automatic retry, goes the other way once, and what
/// brought figures while Safari had no window on screen is used first there from
/// then on. Every site is on its own: three are read at a time.
struct ClaudeSafariReadPlacementPolicy: Equatable, Sendable {
    private struct Read: Equatable, Sendable {
        let placement: ClaudeSafariHostIPCProviderPlacement
        let windowOnScreen: Bool
        let isOtherWay: Bool
    }
    private var reads: [BrowserUsageProvider: Read] = [:]
    private var otherWayNext: Set<BrowserUsageProvider> = []
    private var whileNoneOnScreen = ClaudeSafariHostIPCProviderPlacement.temporaryWindow
    /// A page in the Dock brought nothing last time: with a window on screen,
    /// a silent tab is then followed by another tab.
    private var dockFailed = false

    mutating func placementForNextRead(
        of provider: BrowserUsageProvider,
        hasWindowOnCurrentDesktop: Bool?
    ) -> ClaudeSafariHostIPCProviderPlacement {
        var placement = SafariWindowVisibility.placement(hasWindowOnCurrentDesktop: hasWindowOnCurrentDesktop)
        let windowOnScreen = placement == .existingWindow
        if !windowOnScreen { placement = whileNoneOnScreen }
        let isRetry = otherWayNext.remove(provider) != nil
        let isOtherWay = isRetry && !(windowOnScreen && dockFailed)
        if isOtherWay { placement = placement == .existingWindow ? .temporaryWindow : .existingWindow }
        reads[provider] = Read(placement: placement, windowOnScreen: windowOnScreen, isOtherWay: isOtherWay)
        return placement
    }

    mutating func readEnded(_ status: ClaudeBrowserAutomationStatus, of provider: BrowserUsageProvider) {
        guard let read = reads.removeValue(forKey: provider) else { return }
        switch status {
        case .refreshCompleted:
            if read.placement == .temporaryWindow { dockFailed = false }
            if !read.windowOnScreen { whileNoneOnScreen = read.placement }
        case .tabUnavailable,
             // Safari kept the page unloaded, so nothing showed whose it is.
             .ownedTabOwnershipLost where !read.windowOnScreen:
            if read.placement == .temporaryWindow { dockFailed = true }
            if !read.isOtherWay { otherWayNext.insert(provider) }
        default:
            break
        }
    }
}
