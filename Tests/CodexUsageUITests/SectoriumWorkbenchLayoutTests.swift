import AppKit
import SwiftUI
import Testing
import Vision
import HESectoriumCore
import HESectoriumRuntime
@testable import CodexUsageUI
@testable import CodexUsageMonitor

@Suite(.serialized)
@MainActor struct SectoriumWorkbenchLayoutTests {
    @Test func sectoriumCapacityInputIsBoundedAndRecommendationCannotOverflow() {
        let oneGiB: UInt64 = 1_073_741_824
        #expect(SectoriumCapacityInput.requestedBytes(gib: Int.min) == nil)
        #expect(SectoriumCapacityInput.requestedBytes(gib: 0) == nil)
        #expect(SectoriumCapacityInput.requestedBytes(gib: 1) == oneGiB)
        #expect(SectoriumCapacityInput.requestedBytes(gib: 16_384) == 16_384 * oneGiB)
        #expect(SectoriumCapacityInput.requestedBytes(gib: 16_385) == nil)
        #expect(SectoriumCapacityInput.requestedBytes(gib: Int.max) == nil)
        #expect(SectoriumCapacityInput.recommendedGiB(availableBytes: oneGiB) == nil)
        #expect(SectoriumCapacityInput.recommendedGiB(availableBytes: oneGiB * 10) == 8)
        #expect(SectoriumCapacityInput.recommendedGiB(availableBytes: UInt64.max) == 16_384)
    }

    @Test func sectoriumReadyExternalPrioritizesSafeEjectAndKeepsStopSecondary() {
        func plan(external: Bool, readiness: SectoriumWorkbenchReadiness = .ready,
                  identityVerified: Bool = true, pending: String? = nil,
                  canEject: Bool = true) -> SectoriumWorkbenchActionPlan {
            .make(.init(hasDrive: true, identityVerified: identityVerified, external: external,
                stale: false, inventoryAvailable: true, busy: false, readiness: readiness,
                hasProfile: true, profileFormatVerified: true, legacyState: .none,
                pendingOperation: pending, canBeginEject: canEject,
                canContinueEject: false, canReturnFromEject: false))
        }
        let external = plan(external: true)
        #expect(external.primary == .eject)
        #expect(external.secondary.contains(.stop))
        #expect(!external.secondary.contains(.eject))

        let internalDrive = plan(external: false)
        #expect(internalDrive.primary == .recheck)
        #expect(internalDrive.secondary.contains(.stop))
        #expect(!internalDrive.secondary.contains(.eject))

        #expect(plan(external: true, identityVerified: false).primary == .recheck)
        #expect(plan(external: true, readiness: .partialFailure("fixture" )).primary == .recheck)
        #expect(plan(external: true, pending: "start:interrupted").primary == .resume)
        #expect(plan(external: true, canEject: false).primary == .recheck)
    }

    @Test func sectoriumOrderingPrefersExternalThenStableNames() {
        let externalZ = SectoriumPhysicalDevice(id: "z", bsdName: "disk8", name: "Zeta",
            isExternal: true, identityVerified: true, wholeDeviceBytes: nil, mountedVolumePaths: [],
            volumeUUIDs: [], readBytes: nil, writtenBytes: nil, isVirtual: false)
        let externalA = SectoriumPhysicalDevice(id: "a", bsdName: "disk7", name: "Alpha",
            isExternal: true, identityVerified: true, wholeDeviceBytes: nil, mountedVolumePaths: [],
            volumeUUIDs: [], readBytes: nil, writtenBytes: nil, isVirtual: false)
        let internalDrive = SectoriumPhysicalDevice(id: "i", bsdName: "disk0", name: "System",
            isExternal: false, identityVerified: true, wholeDeviceBytes: nil, mountedVolumePaths: [],
            volumeUUIDs: [], readBytes: nil, writtenBytes: nil, isVirtual: false)
        #expect(SectoriumWorkbenchDeviceOrdering.externalFirst([internalDrive, externalZ, externalA]).map(\.id) == ["a", "z", "i"])
    }

    @Test func sectoriumUnsetSelectionPrefersVerifiedExternalAndKeepsDeliberateChoice() {
        let fixture = HESectoriumKeyboardFixture(isExternal: true)
        defer { fixture.remove() }
        let internalDrive = SectoriumPhysicalDevice(id: "internal-fixture", bsdName: "disk0",
            name: "System", isExternal: false, identityVerified: true, wholeDeviceBytes: nil,
            mountedVolumePaths: [], volumeUUIDs: [], readBytes: nil, writtenBytes: nil, isVirtual: false)
        fixture.store.apply(devices: [internalDrive, fixture.device], profiles: [], readiness: .connected, pending: nil)
        #expect(fixture.store.workbench.selectedDeviceID == fixture.device.id)
        fixture.store.selectDevice(internalDrive.id)
        fixture.store.deactivateWorkbench()
        fixture.store.apply(devices: [fixture.device, internalDrive], profiles: [], readiness: .connected, pending: nil)
        #expect(fixture.store.workbench.selectedDeviceID == internalDrive.id)
    }

    @Test func disabledHESettingsActionCoordinatorDoesNotInvokeItsAction() {
        var activations = 0
        let coordinator = HESectoriumSettingsControlCoordinator { _ in activations += 1 }
        let button = NSButton(title: "Refresh Status", target: nil, action: nil)
        button.isEnabled = false
        coordinator.activate(button)
        #expect(activations == 0)

        button.isEnabled = true
        coordinator.activate(button)
        #expect(activations == 1)
    }


    @Test func initialMainRouteKeepsStorageOnItsOwnTab() throws {
        _ = NSApplication.shared
        let fixture = HESectoriumKeyboardFixture()
        defer { fixture.remove() }
        let controller = MainWindowController(restoresSavedFrame: false)
        controller.attach(
            store: UsageStore.preview(language: .english),
            openSettings: {}, scanAll: {}, refreshAll: {},
            connectCodex: {}, disconnectCodex: {},
            claudeControlState: { .consentRequired }, connectClaude: {}, accuracySyncClaude: {},
            hesectoriumStore: fixture.store
        )
        defer { controller.tearDown() }
        controller.showDestination(.agents)
        let window = try #require(controller.window)
        let content = try #require(window.contentView)
        settle(content)

        let navigation = try #require(descendants(of: content).first {
            $0.accessibilityIdentifier() == "uma.main.navigation"
        } as? NSSegmentedControl)
        let initialRoute = keyViewRoute(in: window)
        let initialIDs = initialRoute.compactMap(accessibilityIdentifier(in:))
        #expect(initialIDs.contains("uma.main.navigation"))
        #expect(!initialIDs.contains("uma.hesectorium.quick-actions"))
        #expect(initialIDs.contains("uma.main.scan"))
        #expect(initialIDs.contains("uma.main.refresh"))
        #expect(initialIDs.contains("uma.main.settings"))

        navigation.selectedSegment = 1
        #expect(navigation.sendAction(try #require(navigation.action), to: navigation.target))
        settle(try #require(window.contentView))
        #expect(window.contentView != nil)
        #expect(navigation.selectedSegment == 1)
        #expect(!keyViewRoute(in: window).contains { $0.accessibilityIdentifier() == "uma.hesectorium.quick-actions" })
    }

    @Test func sectoriumWorkbenchControlsAttachToRealWindowAndFitNarrowContent() async throws {
        _ = NSApplication.shared
        // Since 0.17.2 the workbench's keyboard actions are its native buttons:
        // Refresh and Settings in the header, then each volume's primary action
        // and, for a loaded external volume, Disconnect. Create, the drive menus
        // and Drive details are SwiftUI controls or folded detail, outside the
        // Tab route by design, so they are no longer held to it here. The
        // render-only fixture has a volume in each state and runs no host action.
        let store = HESectoriumStore.isolatedPreviewFixture()
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        settle(host)

        let rows = store.volumeRows
        let loaded = try #require(rows.first { $0.verifiedLoaded == true && $0.isExternal })
        var identifiers: Set<String> = ["uma.sectorium.refresh", "uma.sectorium.settings",
                                        "uma.sectorium.volume-disconnect.\(loaded.id)"]
        rows.forEach { identifiers.insert("uma.sectorium.volume-primary.\($0.id)") }
        let controls = descendants(of: host).compactMap { $0 as? NSButton }
            .filter { identifiers.contains($0.accessibilityIdentifier()) }
        #expect(Set(controls.map { $0.accessibilityIdentifier() }) == identifiers)
        #expect(controls.allSatisfy { $0.window === window })
        let controlFrames = controls.map { $0.convert($0.bounds, to: host) }
        let controlFramesFitNarrowWidth = controlFrames.allSatisfy { $0.minX >= host.bounds.minX && $0.maxX <= host.bounds.maxX }
        #expect(controlFramesFitNarrowWidth,
                "Workbench controls must remain within the narrow attached content width: \(controlFrames)")
        let refresh = try #require(nativeButton("uma.sectorium.refresh", in: host))
        let firstPrimary = try #require(nativeButton("uma.sectorium.volume-primary.\(rows[0].id)", in: host))
        #expect(refresh.convert(refresh.bounds, to: host).midY < firstPrimary.convert(firstPrimary.bounds, to: host).midY,
                "The header actions must come before the first volume's actions.")

        #expect(window.makeFirstResponder(refresh))
        var traversed = Set<String>()
        for _ in 0..<64 {
            window.selectNextKeyView(nil)
            try await Task.sleep(for: .milliseconds(10))
            if let responder = window.firstResponder as? NSView,
               let identifier = accessibilityIdentifier(in: responder), identifiers.contains(identifier) {
                traversed.insert(identifier)
            }
        }
        #expect(traversed == identifiers,
                "Tab must reach every native workbench action; missing \(identifiers.subtracting(traversed))")
    }

    @Test func sectoriumMutationButtonsRequireVerifiedIdentityAndNoPendingOperation() async throws {
        _ = NSApplication.shared
        // A drive whose identity is unverified is listed, but nothing that would
        // write to it is offered: no inline Create or Register. Those are SwiftUI
        // buttons, so what is checked is what renders; the verified drive is the
        // control case that proves the check can see them at all.
        var registerRendered: [Bool: Bool] = [:]
        for identityVerified in [true, false] {
            let fixture = HESectoriumKeyboardFixture(isExternal: false, identityVerified: identityVerified)
            defer { fixture.remove() }
            let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            defer { window.orderOut(nil) }
            try await waitForAvailableInventory(fixture.store)
            settle(host)
            #expect(fixture.store.workbench.devices.contains {
                $0.id == fixture.device.id && $0.identityVerified == identityVerified
            })
            registerRendered[identityVerified] = try recognizedText(in: host)
                .contains { $0.text.localizedCaseInsensitiveContains("Register existing") }
        }
        #expect(registerRendered[true] == true,
                "The verified control case must render the Register route, or the unverified check proves nothing.")
        #expect(registerRendered[false] == false, "An unverified drive must not be offered volume creation or registration.")

        // A pending operation exposes its recovery control, native so that Tab
        // reaches it, and clearing the operation removes it again.
        let observer = HESectoriumHeldDeviceObserver()
        let fixture = HESectoriumKeyboardFixture(observerOverride: observer)
        observer.device = fixture.device
        defer { observer.release(); fixture.remove() }
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await waitForAvailableInventory(fixture.store)
        fixture.store.deactivateWorkbench()
        // Hold later observations and let any already on their way land, so
        // none replaces the injected pending operation with the service's.
        observer.hold()
        settle(host)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: "start:interrupted")
        settle(host)
        let resume = try #require(nativeButton("uma.sectorium.resume", in: host),
                                  "A pending operation must expose its recovery control.")
        #expect(resume.isEnabled && resume.canBecomeKeyView && resume.window === window)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        settle(host)
        #expect(nativeButton("uma.sectorium.resume", in: host) == nil,
                "Clearing the pending operation must remove its recovery control.")
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: "start:interrupted")
        settle(host)
        #expect(nativeButton("uma.sectorium.resume", in: host) != nil,
                "A newly pending operation must expose its recovery control again.")
    }

    @Test func sectoriumMultipleImagesAndStaleSelectionStayBoundToOnePhysicalRoot() async throws {
        _ = NSApplication.shared
        let observer = HESectoriumMultiDeviceObserver(devices: [])
        let fixture = HESectoriumKeyboardFixture(isExternal: true, observerOverride: observer)
        defer { fixture.remove() }
        // A second physical drive with the same display name, so nothing but
        // its identity keeps its volume apart from the first drive's two.
        let sibling = SectoriumPhysicalDevice(id: UUID().uuidString, bsdName: "disk82",
            name: fixture.device.name, isExternal: true, identityVerified: true,
            wholeDeviceBytes: fixture.device.wholeDeviceBytes, mountedVolumePaths: [], volumeUUIDs: [],
            readBytes: nil, writtenBytes: nil, isVirtual: false,
            identityBasis: .uniqueBackingVolumeUUID)
        observer.devices = [fixture.device, sibling]
        func profile(_ name: String, on device: SectoriumPhysicalDevice) -> SectoriumDevelopmentProfile {
            SectoriumDevelopmentProfile(id: UUID().uuidString, name: name, deviceID: device.id,
                backingVolumeUUID: UUID(), backingMountPoint: "/private/tmp/\(device.bsdName)",
                imagePath: "/private/tmp/\(device.bsdName)/\(name).sparsebundle", devVolumeName: name,
                devMountPoint: "/Volumes/\(name)", encrypted: false, caseSensitive: false,
                logicalCapacityBytes: 1024, imageFormat: "UDSB")
        }
        let profiles = [profile("Atlas", on: fixture.device), profile("Borealis", on: fixture.device),
                        profile("Cascade", on: sibling)]
        try FileManager.default.createDirectory(at: fixture.paths.root, withIntermediateDirectories: true)
        try JSONEncoder().encode(profiles).write(to: fixture.paths.sectoriumProfiles, options: .atomic)
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 1100),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await waitForAvailableInventory(fixture.store)
        settle(host)
        #expect(fixture.store.volumeRows.filter { $0.parentDeviceID == fixture.device.id }.count == 2)
        #expect(fixture.store.volumeRows.filter { $0.parentDeviceID == sibling.id }.count == 1)

        // Read top to bottom: each drive's header, then only its own volumes.
        let lines = try recognizedText(in: host).sorted { $0.frame.midY > $1.frame.midY }
        let headers = lines.indices.filter { lines[$0].text.localizedCaseInsensitiveContains(fixture.device.name) }
        #expect(headers.count == 2, "Both same-named drives must render as separate sections: \(lines.map(\.text))")
        let atlas = try #require(lines.firstIndex { $0.text.contains("Atlas") }, "\(lines.map(\.text))")
        let borealis = try #require(lines.firstIndex { $0.text.contains("Borealis") }, "\(lines.map(\.text))")
        let cascade = try #require(lines.firstIndex { $0.text.contains("Cascade") }, "\(lines.map(\.text))")
        func sectionBreaks(between first: Int, and second: Int) -> Int {
            headers.filter { $0 > min(first, second) && $0 < max(first, second) }.count
        }
        #expect(sectionBreaks(between: atlas, and: borealis) == 0,
                "Two images on one drive must render in that drive's section: \(lines.map(\.text))")
        #expect(sectionBreaks(between: atlas, and: cascade) == 1 && sectionBreaks(between: borealis, and: cascade) == 1,
                "The same-named drive's volume must render in its own section: \(lines.map(\.text))")

        // The old test's stale half, no storage action while the topology is
        // being re-checked, needs volumes the service has qualified, and this
        // fixture qualifies none: every action here already reads Recheck. It
        // is covered with real qualification by SectoriumVisibleStateTests
        // ("Selecting another drive rejects an older refresh and waits for its
        // own qualifications", "Uncorrelated native changes and hidden sleep
        // invalidate without losing registrations"), and an unverified row's
        // Recheck by HESectoriumUIContractTests.perVolumePrimaryActionPolicy.
    }

    @Test func sectoriumTwoHardwareOverviewRendersChildCapacityAndSelection() async throws {
        _ = NSApplication.shared
        let observer = HESectoriumMultiDeviceObserver(devices: [])
        let fixture = HESectoriumKeyboardFixture(isExternal: true, observerOverride: observer)
        defer { fixture.remove() }
        let internalDrive = SectoriumPhysicalDevice(id: UUID().uuidString, bsdName: "disk0",
            name: "Internal system drive", isExternal: false, identityVerified: true,
            wholeDeviceBytes: 251_000_193_024, mountedVolumePaths: [], volumeUUIDs: [],
            readBytes: nil, writtenBytes: nil, isVirtual: false)
        observer.devices = [internalDrive, fixture.device]
        let store = fixture.store
        // Saved paths must equal their own standardized form, and Foundation
        // standardizes an existing /private/tmp path to /tmp; this fixture's
        // real temporary root would therefore fail the whole registry closed.
        // A drive's mount point is never under /private, so a /Volumes-style
        // path that does not exist is what a saved registration looks like.
        let profile = SectoriumDevelopmentProfile(id: UUID().uuidString, name: "DEV_APFS",
            deviceID: fixture.device.id, backingVolumeUUID: UUID(), backingMountPoint: "/Volumes/HE-fixture",
            imagePath: "/Volumes/HE-fixture/.DEV_APFS.sparsebundle",
            devVolumeName: "DEV_APFS", devMountPoint: "/Volumes/DEV_APFS", encrypted: false,
            caseSensitive: false, logicalCapacityBytes: 321_912_791_040, imageFormat: "UDSB")
        try FileManager.default.createDirectory(at: fixture.paths.root, withIntermediateDirectories: true)
        try JSONEncoder().encode([profile]).write(to: fixture.paths.sectoriumProfiles, options: .atomic)
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 900),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await waitForAvailableInventory(store)
        settle(host)
        #expect(store.workbench.devices.filter { $0.isVirtual == false }.count == 2,
                "The isolated observer must feed both physical roots to the workbench.")
        #expect(store.volumeRows.contains { $0.id == profile.id && $0.parentDeviceID == fixture.device.id })

        // 0.17.2 dropped the "Selected" marker and the per-drive select buttons;
        // a drive is now chosen for activity inside its folded Drive details.
        // The overview itself still has to hold: the external drive first, its
        // volume's name and capacity inside its section, then the internal one.
        func expectOverview(_ when: String) throws {
            let lines = try recognizedText(in: host).sorted { $0.frame.midY > $1.frame.midY }
            let texts = lines.map(\.text)
            let external = try #require(lines.firstIndex { $0.text.localizedCaseInsensitiveContains(fixture.device.name) }, "\(when): \(texts)")
            let child = try #require(lines.firstIndex { $0.text.contains("DEV_APFS") }, "\(when): \(texts)")
            let capacity = try #require(lines.firstIndex { $0.text.contains("299.8 GiB") }, "\(when): \(texts)")
            let internalLine = try #require(lines.firstIndex { $0.text.localizedCaseInsensitiveContains("Internal system drive") }, "\(when): \(texts)")
            #expect(lines[internalLine].text.localizedCaseInsensitiveContains("disk0")
                    || lines[internalLine].text.localizedCaseInsensitiveContains("disko"),
                    "\(when): the internal title must display its disk identity; OCR can confuse zero with O.")
            #expect(external < child && child < capacity && capacity < internalLine,
                    "\(when): the external drive comes first, with its volume's name and capacity in its own section: \(texts)")
        }
        try expectOverview("Initially")
        // Choosing which drive's activity to show must not move a volume out of
        // its parent's section. The UI route sits inside the folded Drive
        // details, so the selection goes through the store call it makes.
        store.selectDevice(internalDrive.id)
        settle(host)
        #expect(store.workbench.selectedDeviceID == internalDrive.id)
        try expectOverview("After selecting the internal drive")
    }

    @Test func sectoriumExistingImagePickerUsesObservedMountShowsHiddenItemsAndCancelsSafely() throws {
        let fixture = HESectoriumKeyboardFixture()
        defer { fixture.remove() }
        let hiddenImage = fixture.root.appendingPathComponent(".DEV_APFS.sparsebundle", isDirectory: true)
        try FileManager.default.createDirectory(at: hiddenImage, withIntermediateDirectories: true)
        let panel = SectoriumExistingImagePicker.makePanel(
            mountedVolumePaths: [fixture.root.path], prompt: "Adopt")
        #expect(panel.canChooseDirectories && panel.canChooseFiles)
        #expect(!panel.treatsFilePackagesAsDirectories)
        #expect(!panel.allowsMultipleSelection)
        #expect(panel.showsHiddenFiles)
        #expect(panel.directoryURL?.standardizedFileURL.path == fixture.root.standardizedFileURL.path)
        #expect(FileManager.default.fileExists(atPath: hiddenImage.path))
        #expect(SectoriumExistingImagePicker.selectedURL(from: panel, response: .cancel) == nil)

        let noObservedMount = SectoriumExistingImagePicker.makePanel(mountedVolumePaths: [], prompt: "Adopt")
        #expect(SectoriumExistingImagePicker.suggestedDirectoryURL(mountedVolumePaths: []) == nil,
                "Without a current mount observation UMA must not set a chooser location; AppKit may supply its own default.")
        #expect(SectoriumExistingImagePicker.selectedURL(from: noObservedMount, response: .cancel) == nil)
    }

    @Test func sectoriumCachedLegacyVolumeYieldsToCurrentUnverifiedState() async throws {
        _ = NSApplication.shared
        // Rewritten for 0.17.2, which stopped rendering a workbench readiness
        // headline; the old title and summary checks went with it. A cached
        // legacy volume is now a row of its own, and the old test's point still
        // has to hold there: a cached name must not stand in for a current
        // state that could not be verified.
        let observer = HESectoriumHeldDeviceObserver()
        let fixture = HESectoriumKeyboardFixture(observerOverride: observer)
        observer.device = fixture.device
        defer { observer.release(); fixture.remove() }
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await waitForAvailableInventory(fixture.store)
        fixture.store.deactivateWorkbench()
        // Hold every later observation, and let any result already on its way
        // land first, so nothing replaces the injected legacy state with the
        // fixture service's empty one.
        observer.hold()
        settle(host)
        let legacy = HESectoriumService.LegacyDevelopmentDisplay(name: "DEV_NEBULA",
            mountPoint: "/Volumes/Nebula", logicalCapacityBytes: 321_912_791_040, state: .mounted)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected,
                            pending: nil, discoveredLegacy: true, legacyByDevice: [fixture.device.id: legacy])
        settle(host)
        let verified = try recognizedText(in: host).map(\.text)
        #expect(verified.contains { $0.contains("DEV_NEBULA") }, "\(verified)")
        #expect(verified.contains { $0.localizedCaseInsensitiveContains("Register existing volume") },
                "A verified, mounted legacy volume is offered for registration: \(verified)")

        // The refresh voids every cached legacy state before it observes
        // anything, and the held observer keeps it from landing.
        fixture.store.refresh()
        settle(host)
        #expect(fixture.store.legacyDevelopmentByDevice[fixture.device.id]?.state == .unknown)
        let rechecking = try recognizedText(in: host).map(\.text)
        #expect(rechecking.contains { $0.contains("DEV_NEBULA") }, "The volume stays known while it is re-checked: \(rechecking)")
        #expect(!rechecking.contains { $0.localizedCaseInsensitiveContains("Register existing volume") },
                "An unverified legacy volume must not be offered for registration on its cached state: \(rechecking)")
        #expect(rechecking.contains { $0.localizedCaseInsensitiveContains("Recheck") }, "\(rechecking)")
        observer.release()
    }

    @Test func sectoriumEnabledStorageActionsParticipateInAttachedWindowTabTraversal() async throws {
        _ = NSApplication.shared
        // Rewritten for the 0.17.2 per-volume workbench: Start and Stop became a
        // volume's Load and Unload, Disconnect joined them for a loaded external
        // volume, and Resume became Continue operation.
        let store = HESectoriumStore.isolatedPreviewFixture()
        store.apply(devices: store.workbench.devices, profiles: store.workbench.profiles,
                    readiness: .ready, pending: "start:interrupted")
        let loaded = try #require(store.volumeRows.first { $0.verifiedLoaded == true && $0.isExternal })
        let unloaded = try #require(store.volumeRows.first { $0.verifiedLoaded == false && $0.isExternal })
        let actions = [
            ("Load", "uma.sectorium.volume-primary.\(unloaded.id)"),
            ("Unload", "uma.sectorium.volume-primary.\(loaded.id)"),
            ("Disconnect", "uma.sectorium.volume-disconnect.\(loaded.id)"),
            ("Continue operation", "uma.sectorium.resume"),
        ]
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        settle(host)
        let scroll = try #require(descendants(of: host).compactMap { $0 as? NSScrollView }.first)
        let refresh = try #require(nativeButton("uma.sectorium.refresh", in: host))
        func focusRectInViewport(_ view: NSView) -> NSRect {
            view.convert(view.bounds, to: scroll.contentView).insetBy(dx: -6, dy: -6)
        }
        for (title, action) in actions {
            let button = try #require(nativeButton(action, in: host), "Enabled \(title) missing from the window fixture")
            #expect(button.title == title)
            #expect(button.isEnabled)
            #expect(button.window === window)
            #expect(window.makeFirstResponder(refresh))
            var traversed = false
            for _ in 0..<96 {
                window.selectNextKeyView(nil)
                try await Task.sleep(for: .milliseconds(5))
                if window.firstResponder === button {
                    traversed = true
                    #expect(scroll.contentView.bounds.contains(focusRectInViewport(button)),
                            "Forward focus must bring enabled \(title) into the viewport.")
                    break
                }
            }
            #expect(traversed, "Forward Tab must reach enabled \(title) in the real attached NSWindow fixture")
            var restored = false
            for _ in 0..<96 {
                if window.firstResponder === refresh { restored = true; break }
                window.selectPreviousKeyView(nil)
                try await Task.sleep(for: .milliseconds(5))
                if let responder = window.firstResponder as? NSView {
                    #expect(scroll.contentView.bounds.contains(focusRectInViewport(responder)),
                            "Every reverse-focused responder must remain visible while traversing from \(title).")
                } else {
                    Issue.record("Reverse traversal left the attached view responder route before restoring Refresh: \(String(describing: window.firstResponder))")
                }
            }
            #expect(restored, "Reverse traversal must restore Refresh after \(title).")
        }
    }

    @Test func sectoriumJournaledReturnParticipatesInAttachedWindowTabTraversal() async throws {
        _ = NSApplication.shared
        // Rewritten for 0.17.2. Its ready-mode half, a whole-drive eject offered
        // with no volume loaded, went with the redesign: the workbench now
        // disconnects a drive through a loaded volume's Disconnect, held to the
        // Tab route by the storage-actions test. The journaled return is the
        // only way back from an interrupted disconnect, and still has to be
        // reachable from the keyboard.
        let fixture = HESectoriumKeyboardFixture(ejectMode: .journaledReturn)
        defer { fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        #expect(fixture.service.canReturnFromWholeDeviceEject(physicalIdentity: fixture.device.id),
                "The isolated service must accept the recoverable journal.")
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        for _ in 0..<200 {
            settle(host)
            if fixture.store.canReturnFromWholeDeviceEject { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(fixture.store.canReturnFromWholeDeviceEject,
                "The store must establish the return from the durable journal.")
        #expect(fixture.store.workbench.pendingOperation?.hasPrefix("eject:") == true)
        #expect(try JSONStateStore(url: fixture.paths.state).load().ejectIntent)
        settle(host)
        let scroll = try #require(descendants(of: host).compactMap { $0 as? NSScrollView }.first)
        let button = try #require(nativeButton("uma.sectorium.return-to-development", in: host),
                                  "The journaled return must be a native, focusable control.")
        let refresh = try #require(nativeButton("uma.sectorium.refresh", in: host))
        #expect(button.isEnabled)
        #expect(button.canBecomeKeyView)
        #expect(button.window === window)
        let focusRect = { (view: NSView) in
            view.convert(view.bounds, to: scroll.contentView).insetBy(dx: -6, dy: -6)
        }
        #expect(window.makeFirstResponder(refresh))
        var reached = false
        for _ in 0..<96 {
            window.selectNextKeyView(nil)
            try await Task.sleep(for: .milliseconds(5))
            if window.firstResponder === button {
                reached = true
                #expect(scroll.contentView.bounds.contains(focusRect(button)),
                        "Forward focus must keep the journaled return in view.")
                break
            }
        }
        #expect(reached, "Forward attached-window Tab must reach the journaled return.")
        var restored = false
        for _ in 0..<96 {
            if window.firstResponder === refresh { restored = true; break }
            window.selectPreviousKeyView(nil)
            try await Task.sleep(for: .milliseconds(5))
            if let responder = window.firstResponder as? NSView {
                #expect(scroll.contentView.bounds.contains(focusRect(responder)),
                        "Reverse focus must remain visible after the journaled return.")
            }
        }
        #expect(restored, "Reverse Tab must restore Refresh after the journaled return.")
    }

    @Test func sectoriumLocalSamplingConsentRequiresVerifiedIdentity() async throws {
        // Rewritten for 0.17.2, which moved the consent switch into an internal
        // drive's folded Drive details as a SwiftUI toggle; its old native
        // control and Tab stop went with it. What it guards stays: AUV reads an
        // internal drive's whole-drive I/O only with consent, and only consent
        // given to a drive whose identity is verified.
        let fixture = HESectoriumKeyboardFixture(isExternal: false)
        defer { fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        fixture.store.activateWorkbench()
        defer { fixture.store.deactivateWorkbench() }
        try await waitForAvailableInventory(fixture.store)
        let unverified = SectoriumPhysicalDevice(id: fixture.device.id, bsdName: fixture.device.bsdName,
            name: fixture.device.name, isExternal: false, identityVerified: false,
            wholeDeviceBytes: fixture.device.wholeDeviceBytes, mountedVolumePaths: [], volumeUUIDs: [],
            readBytes: nil, writtenBytes: nil, isVirtual: false)
        fixture.store.apply(devices: [unverified], profiles: [], readiness: .unknown("Identity unavailable"), pending: nil)
        #expect(fixture.store.workbench.selectedDeviceID == fixture.device.id)
        fixture.store.setLocalDeviceSamplingConsent(true, for: fixture.device.id)
        waitForIOCalls(fixture.ioSampler, count: 1)
        #expect(!fixture.store.isLocalDeviceSamplingConsented(fixture.device.id),
                "Consent must not be recorded for a drive whose identity is unverified.")
        #expect(fixture.ioSampler.sampledNames.isEmpty, "An unverified internal drive must not be sampled.")

        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.setLocalDeviceSamplingConsent(true, for: fixture.device.id)
        #expect(fixture.store.isLocalDeviceSamplingConsented(fixture.device.id))
        waitForIOCalls(fixture.ioSampler, count: 1)
        #expect(fixture.ioSampler.sampledNames.contains(fixture.device.bsdName),
                "Consent to a verified internal drive starts its whole-drive sampling.")
    }

    @Test func sectoriumConsentedInternalBackingAnchorNeverInvokesWholeMediaProvider() async throws {
        let provider = HESectoriumKeyboardIOProviderSpy()
        let fixture = HESectoriumKeyboardFixture(isExternal: false,
            ioSamplerOverride: SectoriumDeviceIOSampler(provider: provider))
        defer { fixture.remove() }
        let backingID = UUID()
        let anchored = SectoriumPhysicalDevice(id: backingID.uuidString, bsdName: fixture.device.bsdName,
            name: fixture.device.name, isExternal: false, identityVerified: true,
            wholeDeviceBytes: fixture.device.wholeDeviceBytes, mountedVolumePaths: [fixture.root.path],
            volumeUUIDs: [backingID], readBytes: nil, writtenBytes: nil,
            volumeMembers: [.init(volumeUUID: backingID, bsdName: "disk81s1", mountPoint: fixture.root.path)],
            topologyComplete: true, isVirtual: false, identityBasis: .uniqueBackingVolumeUUID,
            requiresFreshParentCheck: true)
        #expect(anchored.identityVerified)
        #expect(anchored.wholeMediaUUID == nil)
        fixture.store.apply(devices: [anchored], profiles: [], readiness: .connected, pending: nil)
        fixture.store.selectDevice(anchored.id)
        fixture.store.activateWorkbench()
        try await waitForAvailableInventory(fixture.store)
        fixture.store.apply(devices: [anchored], profiles: [], readiness: .connected, pending: nil)
        #expect(fixture.store.workbench.selectedDeviceID == anchored.id)
        fixture.store.setLocalDeviceSamplingConsent(true, for: anchored.id)
        #expect(fixture.store.isLocalDeviceSamplingConsented(anchored.id))
        fixture.store.sampleSelectedDeviceIO()
        try await Task.sleep(for: .milliseconds(100))
        #expect(provider.requestedNames.isEmpty,
            "An internal backing-volume anchor without whole-media UUID cannot reach the whole-media provider.")
        #expect(fixture.runner.targetedInfoNames.isEmpty)
        #expect(!fixture.store.workbench.io.isFresh)
        fixture.store.deactivateWorkbench()
    }

    @Test func sectoriumSamplingRequiresPageSelectionAndLocalConsent() throws {
        let fixture = HESectoriumKeyboardFixture(isExternal: false)
        defer { fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        #expect(fixture.store.workbench.selectedDeviceID == fixture.device.id)
        #expect(fixture.store.workbench.devices.first(where: { $0.id == fixture.device.id })?.identityVerified == true)
        fixture.store.setLocalDeviceSamplingConsent(true, for: fixture.device.id)
        #expect(!fixture.store.isLocalDeviceSamplingConsented(fixture.device.id),
                "Local-disk consent cannot be set while the workbench page is inactive.")
        fixture.store.activateWorkbench()

        fixture.store.sampleSelectedDeviceIO()
        #expect(fixture.ioSampler.sampledNames.isEmpty)
        #expect(!fixture.store.isLocalDeviceSamplingConsented(fixture.device.id))

        fixture.store.setLocalDeviceSamplingConsent(true, for: fixture.device.id)
        #expect(fixture.store.isLocalDeviceSamplingConsented(fixture.device.id))
        waitForIOCalls(fixture.ioSampler, count: 1)
        #expect(fixture.ioSampler.sampledNames == [fixture.device.bsdName])
        #expect(fixture.runner.targetedInfoNames == [fixture.device.bsdName])

        fixture.store.setLocalDeviceSamplingConsent(false, for: fixture.device.id)
        #expect(fixture.store.workbench.io.readBytesPerSecond == nil)
        fixture.store.sampleSelectedDeviceIO()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        #expect(fixture.ioSampler.sampledNames == [fixture.device.bsdName])

        fixture.store.setLocalDeviceSamplingConsent(true, for: fixture.device.id)
        waitForIOCalls(fixture.ioSampler, count: 2)
        fixture.store.pauseSamplingForSleep()
        fixture.store.sampleSelectedDeviceIO()
        #expect(fixture.store.workbench.io.isFresh == false)
        #expect(fixture.ioSampler.sampledNames.count == 2)
        fixture.store.resumeSamplingAfterWake()
        fixture.store.deactivateWorkbench()
        #expect(!fixture.store.isLocalDeviceSamplingConsented(fixture.device.id))
        fixture.store.sampleSelectedDeviceIO()
        #expect(fixture.ioSampler.sampledNames.count == 2)
    }

    @Test func sectoriumIORatesBecomeUnknownAcrossCounterResetOrSamplingGap() {
        let baseline = SectoriumDeviceIOCounters(readBytes: 100, writtenBytes: 200)
        let later = SectoriumDeviceIOCounters(readBytes: 600, writtenBytes: 1_200)
        let valid = HESectoriumStore.rateReading(previous: baseline, current: later, elapsed: 1)
        #expect(valid.isFresh)
        #expect(valid.readBytesPerSecond == 500)
        #expect(valid.writtenBytesPerSecond == 1_000)

        #expect(!HESectoriumStore.rateReading(previous: later, current: baseline, elapsed: 1).isFresh)
        #expect(!HESectoriumStore.rateReading(previous: baseline, current: later, elapsed: 0.2).isFresh)
        #expect(!HESectoriumStore.rateReading(previous: baseline, current: later, elapsed: 4).isFresh)
    }

    @Test func sectoriumIOSampleHistoryRetainsOnlyTheLatestSixtySecondsInMemory() {
        let history = (0..<130).map { index in
            SectoriumIOSampleHistoryEntry(deviceID: "selected", counters: .init(readBytes: UInt64(index), writtenBytes: UInt64(index)),
                                          uptime: TimeInterval(index))
        }
        let retained = HESectoriumStore.prunedIOHistory(history, now: 129)
        #expect(retained.count == 61)
        #expect(retained.first?.uptime == 69)
        #expect(retained.last?.uptime == 129)
        #expect(HESectoriumStore.prunedIOHistory(history + [
            .init(deviceID: "selected", counters: .init(readBytes: 200, writtenBytes: 200), uptime: 130)
        ], now: 129).last?.uptime == 129)
    }

    @Test func sectoriumIOHistoryResetsOnDisconnectAndReconnect() throws {
        let fixture = HESectoriumKeyboardFixture(isExternal: true)
        defer { fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.activateWorkbench()
        fixture.store.sampleSelectedDeviceIO()
        waitForIOCalls(fixture.ioSampler, count: 1)

        fixture.store.apply(devices: [], profiles: [], readiness: .ejected, pending: nil)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.sampleSelectedDeviceIO()
        waitForIOCalls(fixture.ioSampler, count: 2)
        #expect(!fixture.store.workbench.io.isFresh,
                "A remounted or reappeared device must establish a new counter baseline after disconnect.")
    }

    @Test func sectoriumExternalSamplingRevalidatesAndSamplesOnlyTheSelectedWholeDisk() {
        let fixture = HESectoriumKeyboardFixture(isExternal: true)
        defer { fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.activateWorkbench()
        fixture.store.sampleSelectedDeviceIO()
        waitForIOCalls(fixture.ioSampler, count: 1)

        #expect(fixture.ioSampler.sampledNames == [fixture.device.bsdName])
        #expect(fixture.runner.targetedInfoNames == [fixture.device.bsdName])
        fixture.store.deactivateWorkbench()
        fixture.store.sampleSelectedDeviceIO()
        #expect(fixture.ioSampler.sampledNames == [fixture.device.bsdName])
    }

    @Test func staleSamplingCompletionCannotRestoreReadingOrBecomeTheNextBaseline() {
        let fixture = HESectoriumKeyboardFixture(isExternal: true)
        defer { fixture.remove() }
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.selectDevice(fixture.device.id)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.ioSampler.holdNextSample()
        fixture.store.activateWorkbench()
        fixture.store.sampleSelectedDeviceIO()
        #expect(fixture.ioSampler.waitForHeldSample(), "The controlled sampler did not reach its suspended return point.")

        fixture.store.selectDevice(nil)
        fixture.ioSampler.releaseHeldSample()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(fixture.store.workbench.io.readBytesPerSecond == nil)
        #expect(!fixture.store.workbench.io.isFresh)

        fixture.store.selectDevice(fixture.device.id)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .connected, pending: nil)
        fixture.store.sampleSelectedDeviceIO()
        waitForIOCalls(fixture.ioSampler, count: 2)
        #expect(!fixture.store.workbench.io.isFresh,
                "A discarded stale completion must not seed the next selected-device rate baseline.")
    }

    @Test func sectoriumRefreshInvalidatesReadyAndBlocksIdentityActionsUntilObservation() async throws {
        _ = NSApplication.shared
        let observer = HESectoriumHeldDeviceObserver()
        let fixture = HESectoriumKeyboardFixture(observerOverride: observer)
        observer.device = fixture.device
        defer { observer.release(); fixture.remove() }
        fixture.store.selectDevice(fixture.device.id)
        // The list appears before the first observation has ended, and a
        // refresh made in between is folded into it.
        for _ in 0..<400 {
            if fixture.store.inventoryState == .available, fixture.store.hasObservedStatus { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(fixture.store.inventoryState == .available && fixture.store.hasObservedStatus)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .ready, pending: nil)
        observer.hold()
        fixture.store.refresh()
        #expect(fixture.store.inventoryState == .loading)
        #expect(fixture.store.workbench.readiness != .ready)
        #expect(!fixture.store.discoveredLegacyDisk)
        #expect(try await observer.waitUntilEntered())
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 620),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        settle(host)
        let identityActions: Set<String> = ["uma.sectorium.create", "uma.sectorium.adopt", "uma.sectorium.start", "uma.sectorium.stop"]
        #expect(!descendants(of: host).compactMap { $0 as? NSButton }
            .contains { identityActions.contains($0.accessibilityIdentifier()) })
        observer.release()
        for _ in 0..<40 {
            if fixture.store.inventoryState == .available { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(fixture.store.inventoryState == .available)
        fixture.store.apply(devices: [fixture.device], profiles: [], readiness: .ready, pending: nil)
        observer.fail()
        fixture.store.refresh()
        #expect(fixture.store.workbench.readiness != .ready)
        for _ in 0..<40 {
            if fixture.store.inventoryState == .unavailable { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(fixture.store.inventoryState == .unavailable)
        #expect(fixture.store.workbench.devices.isEmpty)
        #expect(fixture.store.workbench.readiness != .ready)
    }

    @Test func sectoriumLateFailedRefreshCannotReplaceNewerInventory() async throws {
        let observer = HESectoriumHeldDeviceObserver()
        let fixture = HESectoriumKeyboardFixture(observerOverride: observer)
        observer.device = fixture.device
        defer { observer.release(); fixture.remove() }
        // Since 0.17.2 a visible surface is what loads the inventory; selecting
        // a drive does no I/O of its own.
        fixture.store.activateWorkbench()
        defer { fixture.store.deactivateWorkbench() }
        try await waitForAvailableInventory(fixture.store)
        // The drive list is shown before the first observation has ended. A
        // refresh asked for in between would wait behind it and keep the list.
        for _ in 0..<400 {
            if fixture.store.hasObservedStatus { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        try #require(fixture.store.hasObservedStatus)
        observer.holdNextOnly()
        fixture.store.refresh()
        #expect(try await observer.waitUntilEntered())
        #expect(fixture.store.inventoryState != .available,
                "A foreground refresh must drop the earlier inventory until it is observed again.")
        // A second refresh no longer races the first: it is queued behind it.
        // The first then fails late, and the newer request must still run and
        // be what the workbench ends up showing.
        fixture.store.refresh()
        observer.failNextOnly()
        observer.release()
        for _ in 0..<80 {
            if fixture.store.inventoryState == .available { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(fixture.store.inventoryState == .available,
                "The refresh requested after the failing one must replace its failure.")
        #expect(fixture.store.workbench.devices == [fixture.device])
    }

    @Test func sectoriumSettingsSheetClosesAndReturnsFocusInAttachedWindow() async throws {
        _ = NSApplication.shared
        NSApp.activate(ignoringOtherApps: true)
        let fixture = HESectoriumKeyboardFixture()
        defer { fixture.remove() }
        let host = NSHostingView(rootView: SectoriumWorkbenchView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 620),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        settle(host)
        let settings = try #require(descendants(of: host).compactMap { $0 as? NSButton }
            .first { $0.accessibilityIdentifier() == "uma.sectorium.settings" })
        let actualButtonWindow = settings.window
        print("SETTINGS_OWNER_OBSERVATION expectedWindow=\(ObjectIdentifier(window)) buttonWindow=\(String(describing: actualButtonWindow.map(ObjectIdentifier.init))) same=\(actualButtonWindow === window)")
        let sheetForTestWindow = { NSApp.windows.first { $0.isSheet && $0.sheetParent === window } }
        #expect(window.makeFirstResponder(settings))
        #expect(settings.isEnabled && settings.action != nil && settings.target != nil)
        settings.performClick(nil)
        for _ in 0..<40 {
            if sheetForTestWindow() != nil { break }
            try await Task.sleep(for: .milliseconds(25))
            settle(host)
        }
        let windowState = NSApp.windows.map {
            "id=\(ObjectIdentifier($0))|title=\($0.title)|visible=\($0.isVisible)|sheet=\($0.isSheet)|parent=\(String(describing: $0.sheetParent.map(ObjectIdentifier.init)))"
        }.joined(separator: "; ")
        print("SETTINGS_SHEET_OBSERVATION expectedWindow=\(ObjectIdentifier(window)) buttonWindow=\(String(describing: actualButtonWindow.map(ObjectIdentifier.init))) attached=\(String(describing: window.attachedSheet.map(ObjectIdentifier.init))) windows={\(windowState)}")
        let sheet = try #require(sheetForTestWindow(),
            "The Settings control activated but no attached sheet appeared. Windows: \(windowState)")
        #expect(sheet.isSheet)
        #expect(sheet.sheetParent === window)
        let content = try #require(sheet.contentView)
        sheet.layoutIfNeeded()
        settle(content)
        let close = try #require(descendants(of: content).first {
            $0.accessibilityIdentifier() == "uma.sectorium.settings.close"
        }, "Sheet identifiers: \(descendants(of: content).map { $0.accessibilityIdentifier() })")
        #expect(close.window === sheet)
        click(close, in: sheet)
        settle(host)
        for _ in 0..<20 {
            if sheetForTestWindow() == nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.attachedSheet == nil)
        #expect(sheetForTestWindow() == nil)
        for _ in 0..<20 {
            if (window.firstResponder as? NSView).flatMap(accessibilityIdentifier(in:)) == "uma.sectorium.settings" { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect((window.firstResponder as? NSView).flatMap(accessibilityIdentifier(in:)) == "uma.sectorium.settings")

        let reopenedSettings = try #require(descendants(of: host).first {
            $0.accessibilityIdentifier() == "uma.sectorium.settings"
        })
        click(reopenedSettings, in: window)
        for _ in 0..<40 {
            if sheetForTestWindow() != nil { break }
            try await Task.sleep(for: .milliseconds(25))
            settle(host)
        }
        let reopenedSheet = try #require(sheetForTestWindow())
        #expect(reopenedSheet.isSheet)
        #expect(reopenedSheet.sheetParent === window)
        let reopenedContent = try #require(reopenedSheet.contentView)
        settle(reopenedContent)
        let reopenedClose = try #require(descendants(of: reopenedContent).first {
            $0.accessibilityIdentifier() == "uma.sectorium.settings.close"
        })
        #expect(reopenedSheet.makeFirstResponder(reopenedClose))
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: reopenedSheet.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        reopenedSheet.sendEvent(escape)
        for _ in 0..<20 {
            if sheetForTestWindow() == nil,
               (window.firstResponder as? NSView).flatMap(accessibilityIdentifier(in:)) == "uma.sectorium.settings" { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.attachedSheet == nil)
        #expect(sheetForTestWindow() == nil)
        #expect((window.firstResponder as? NSView).flatMap(accessibilityIdentifier(in:)) == "uma.sectorium.settings")
    }

    @Test func hesSettingsActionsReceiveVisibleForwardAndReverseWindowFocus() async throws {
        _ = NSApplication.shared
        let fixture = HESectoriumKeyboardFixture()
        defer { fixture.remove() }
        let host = NSHostingView(rootView: HESectoriumSettingsView(store: fixture.store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 552),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        settle(host)
        try await waitForAvailableInventory(fixture.store)
        settle(host)
        let expected: Set<String> = [
            "uma.settings.hesectorium.install", "uma.settings.hesectorium.repair",
            "uma.settings.hesectorium.automation", "uma.settings.hesectorium.refresh"
        ]
        let eject = try #require(descendants(of: host).compactMap { $0 as? NSButton }
            .first { $0.accessibilityIdentifier() == "uma.settings.hesectorium.eject" })
        #expect(!eject.isEnabled, "A drive without a verified eject checkpoint must not expose an active eject control.")
        var forward: Set<String> = []
        for _ in 0..<48 {
            window.selectNextKeyView(nil)
            try await Task.sleep(for: .milliseconds(10))
            if let view = window.firstResponder as? NSView,
               let identifier = accessibilityIdentifier(in: view), expected.contains(identifier) {
                forward.insert(identifier)
                if let control = view as? NSControl { #expect(control.focusRingType != .none) }
            }
        }
        #expect(forward == expected)

        let refresh = try #require(descendants(of: host).first {
            $0.accessibilityIdentifier() == "uma.settings.hesectorium.refresh"
        })
        #expect(window.makeFirstResponder(refresh))
        var reverse: Set<String> = []
        for _ in 0..<24 {
            window.selectPreviousKeyView(nil)
            try await Task.sleep(for: .milliseconds(10))
            if let view = window.firstResponder as? NSView,
               let identifier = accessibilityIdentifier(in: view), expected.contains(identifier) {
                reverse.insert(identifier)
            }
        }
        #expect(reverse == expected)
    }

    private func waitForIOCalls(_ sampler: HESectoriumKeyboardIOSampler, count: Int) {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline && sampler.sampledNames.count < count {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func nativeButton(_ identifier: String, in host: NSView) -> NSButton? {
        descendants(of: host).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == identifier }
    }

    private func waitForAvailableInventory(_ store: HESectoriumStore) async throws {
        for _ in 0..<80 {
            if store.inventoryState == .available { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(store.inventoryState == .available, "The fixture inventory must finish before testing enabled native controls.")
    }

    private func settle(_ host: NSView) {
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
    }

    private func keyViewRoute(in window: NSWindow) -> [NSView] {
        guard window.makeFirstResponder(window) else { return [] }
        var route: [NSView] = []
        var seen = Set<ObjectIdentifier>()
        for _ in 0..<160 {
            window.selectNextKeyView(nil)
            guard let view = window.firstResponder as? NSView else { continue }
            guard seen.insert(ObjectIdentifier(view)).inserted else { break }
            route.append(view)
        }
        return route
    }

    private func accessibilityIdentifier(in view: NSView) -> String? {
        var current: NSView? = view
        while let candidate = current {
            let identifier = candidate.accessibilityIdentifier()
            if !identifier.isEmpty { return identifier }
            current = candidate.superview
        }
        return nil
    }

    private func recognizedText(in host: NSView) throws -> [(text: String, frame: CGRect)] {
        let bounds = host.bounds
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: max(1, Int(bounds.width)), pixelsHigh: max(1, Int(bounds.height)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            "Allocate a bitmap for rendered overview verification.")
        host.cacheDisplay(in: bounds, to: bitmap)
        let cgImage = try #require(bitmap.cgImage, "The hosted overview bitmap must expose pixels for visible-text verification; bounds=\(bounds), bytes=\(bitmap.bytesPerRow).")
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return (text, observation.boundingBox)
        }
    }

    private func descendants(of view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(descendants) }

}

@MainActor private func click(_ view: NSView, in window: NSWindow) {
    let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
        window.sendEvent(event)
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}

private enum HESectoriumKeyboardEjectMode { case none, ready, journaledReturn }

@MainActor private struct HESectoriumKeyboardFixture {
    let root: URL
    let paths: HESectoriumPaths
    let service: HESectoriumService
    let store: HESectoriumStore
    let device: SectoriumPhysicalDevice
    let runner: HESectoriumKeyboardRunner
    let ioSampler: HESectoriumKeyboardIOSampler
    init(isExternal: Bool = true, identityVerified: Bool = true,
         ejectMode: HESectoriumKeyboardEjectMode = .none,
         observerOverride: SectoriumDeviceObserving? = nil,
         ioSamplerOverride: SectoriumDeviceIOCounterSampling? = nil) {
        root = URL(fileURLWithPath: "/private/tmp/hesectorium-keyboard-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        paths = HESectoriumPaths(root: root.appendingPathComponent("support", isDirectory: true))
        let mediaUUID = UUID()
        device = SectoriumPhysicalDevice(id: identityVerified ? mediaUUID.uuidString : "unverified-disk81",
            bsdName: "disk81", name: "Fixture drive",
            isExternal: isExternal, identityVerified: identityVerified, wholeDeviceBytes: 1024 * 1024 * 1024,
            mountedVolumePaths: [], volumeUUIDs: [], readBytes: nil, writtenBytes: nil,
            isVirtual: false)
        runner = HESectoriumKeyboardRunner(device: device)
        ioSampler = HESectoriumKeyboardIOSampler()
        let stateStore: DurableStateStore
        let ejectDriver: WholeDeviceEjectDriving?
        if ejectMode == .none {
            stateStore = HESectoriumKeyboardStateStore()
            ejectDriver = nil
        } else {
            let physicalVolume = "\(UUID().uuidString.lowercased())|disk81s1"
            let imageVolume = "\(UUID().uuidString.lowercased())|disk31s1"
            let topology = WholeDeviceTopology(physicalIdentity: device.id, bsdName: device.bsdName,
                isWholeDevice: true, isExternal: true, isSystemDevice: false, inventoryComplete: true,
                volumes: [.init(identity: physicalVolume, mounted: true)],
                images: [.init(identity: "image:disk30", attached: true,
                    volumeIdentities: [imageVolume], mountedVolumeIdentities: [imageVolume])])
            let durableStore = JSONStateStore(url: paths.state)
            if ejectMode == .journaledReturn {
                let journal = WholeDeviceEjectJournalRecord(operationID: UUID().uuidString,
                    target: topology, phase: .interrupted,
                    completedSteps: ["unmountImageVolumes:image:disk30"],
                    lastReceipt: .busy("fixture busy before detach"), lastIssuedAction: .imageVolumesUnmount)
                let initial = try! durableStore.load()
                let encoded = try! JSONEncoder().encode(journal).base64EncodedString()
                let persisted = try! durableStore.compareAndSwap(expectedRevision: initial.revision,
                    newState: StoragePersistentState(revision: initial.revision + 1, ejectIntent: true,
                        operationID: journal.operationID, workbenchOperation: "eject:\(journal.operationID)",
                        workbenchPhase: "eject:interrupted", workbenchTarget: encoded,
                        workbenchCompletedStep: journal.completedSteps.last))
                precondition(persisted, "The return fixture requires a durable journal")
            }
            stateStore = durableStore
            ejectDriver = HESectoriumKeyboardEjectDriver(topology: topology)
        }
        service = HESectoriumService(paths: paths, backend: HESectoriumKeyboardBackend(),
            store: stateStore, operationLock: HESectoriumKeyboardLock(),
            installer: HESectoriumInstaller(paths: paths, home: root), runner: runner,
            identityPolicy: .expected, agentStatusProvider: UnknownAgentStatusProvider(),
            sectoriumDeviceObserver: observerOverride ?? HESectoriumKeyboardDeviceObserver(device: device),
            sectoriumDeviceIOSampler: ioSamplerOverride ?? ioSampler, wholeDeviceEjectDriverOverride: ejectDriver)
        store = HESectoriumStore(service: service, sampleIntervalNanoseconds: 60_000_000_000)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private final class HESectoriumKeyboardEjectDriver: WholeDeviceEjectDriving {
    let topology: WholeDeviceTopology
    init(topology: WholeDeviceTopology) { self.topology = topology }
    func observe(physicalIdentity: String) -> WholeDeviceTopology? {
        physicalIdentity == topology.physicalIdentity ? topology : nil
    }
    func unmountImageVolumesNonForce(_ imageIdentity: String, volumeIdentities: [String],
                                     from target: WholeDeviceTopology) -> WholeDeviceActionReceipt { .busy("fixture forbids mutation") }
    func detachImageNonForce(_ imageIdentity: String, from target: WholeDeviceTopology) -> WholeDeviceActionReceipt { .busy("fixture forbids mutation") }
    func unmountAllPhysicalVolumesNonForce(_ target: WholeDeviceTopology) -> WholeDeviceActionReceipt { .busy("fixture forbids mutation") }
    func ejectWholeDeviceNonForce(_ target: WholeDeviceTopology) -> WholeDeviceActionReceipt { .busy("fixture forbids mutation") }
    func presence(physicalIdentity: String) -> WholeDevicePresence { .present }
    func presence(of target: WholeDeviceTopology) -> WholeDevicePresence {
        target.physicalIdentity == topology.physicalIdentity ? .present : .unknown("fixture target mismatch")
    }
    func freshReturnIdentityMatches(_ journal: WholeDeviceEjectJournalRecord) -> Bool {
        guard journal.target.matchesPhysicalIdentityAndVolumes(topology),
              topology.volumes.allSatisfy(\.mounted),
              topology.images.count == journal.target.images.count else { return false }
        let expected = Dictionary(uniqueKeysWithValues: journal.target.images.map { ($0.identity, Set($0.volumeIdentities)) })
        return topology.images.allSatisfy { image in
            image.attached && image.mountedVolumeIdentities.map(Set.init) == expected[image.identity]
                && Set(image.volumeIdentities) == expected[image.identity]
        }
    }
}

private final class HESectoriumHeldDeviceObserver: SectoriumDeviceObserving {
    private let condition = NSCondition()
    var device: SectoriumPhysicalDevice?
    private var holding = false
    private var holdRemaining: Int? = nil
    private var entered = false
    private var failing = false
    private var failRemaining = 0
    func hold() { condition.lock(); holding = true; holdRemaining = nil; entered = false; condition.unlock() }
    func holdNextOnly() { condition.lock(); holding = true; holdRemaining = 1; entered = false; condition.unlock() }
    func fail() { condition.lock(); failing = true; condition.unlock() }
    /// Fails only the observation it is next released into, so a refresh
    /// queued behind a failing one can still succeed.
    func failNextOnly() { condition.lock(); failRemaining = 1; condition.unlock() }
    func release() { condition.lock(); holding = false; condition.broadcast(); condition.unlock() }
    /// Waits without blocking: the refresh it waits for may still need the
    /// main actor, which is where these tests run.
    @MainActor func waitUntilEntered() async throws -> Bool {
        let deadline = Date().addingTimeInterval(10) // a cold first run can take over 2 s
        while Date() < deadline {
            if condition.withLock({ entered }) { return true }
            try await Task.sleep(for: .milliseconds(5))
        }
        return false
    }
    func observeDevices() throws -> [SectoriumPhysicalDevice] {
        condition.lock()
        let shouldHold = holding && (holdRemaining == nil || holdRemaining! > 0)
        if let remaining = holdRemaining { holdRemaining = max(0, remaining - 1) }
        entered = true
        condition.broadcast()
        while shouldHold && holding { condition.wait() }
        let shouldFail = failing || failRemaining > 0
        failRemaining = max(0, failRemaining - 1)
        let observedDevice = device
        condition.unlock()
        if shouldFail { throw SectoriumDeviceCatalogError.commandFailed("fixture permission denied") }
        return observedDevice.map { [$0] } ?? []
    }
}

private final class HESectoriumKeyboardDeviceObserver: SectoriumDeviceObserving {
    let device: SectoriumPhysicalDevice
    init(device: SectoriumPhysicalDevice) { self.device = device }
    func observeDevices() throws -> [SectoriumPhysicalDevice] { [device] }
}

private final class HESectoriumMultiDeviceObserver: SectoriumDeviceObserving {
    var devices: [SectoriumPhysicalDevice]
    init(devices: [SectoriumPhysicalDevice]) { self.devices = devices }
    func observeDevices() throws -> [SectoriumPhysicalDevice] { devices }
}

private final class HESectoriumKeyboardStateStore: DurableStateStore {
    private var state = StoragePersistentState(ejectIntent: false)
    func load() throws -> StoragePersistentState { state }
    func compareAndSwap(expectedRevision: UInt64, newState: StoragePersistentState) throws -> Bool {
        guard state.revision == expectedRevision else { return false }
        state = newState
        return true
    }
}

private final class HESectoriumKeyboardLock: OperationLock {
    func acquire() -> Bool { true }
    func release() {}
}

private final class HESectoriumKeyboardBackend: StorageBackend {
    func observeOuter() -> VolumeIdentity? { nil }
    func observe() -> StorageObservation? { nil }
    func attachImage() -> CommandOutcome { .init(exitCode: 97, detail: "fixture forbids storage commands") }
    func assessOccupancy(scope: OccupancyScope) -> OccupancyAssessment { .incomplete(reason: "fixture has no live occupancy") }
    func perform(_ step: EjectStep) -> CommandOutcome { .init(exitCode: 97, detail: "fixture forbids storage commands") }
    func finalOuterState() -> FinalOuterState { .unknown("fixture forbids storage commands") }
}

private final class HESectoriumKeyboardRunner: HESectoriumCommandRunning {
    let device: SectoriumPhysicalDevice?
    private(set) var targetedInfoNames: [String] = []
    init(device: SectoriumPhysicalDevice? = nil) { self.device = device }
    func run(_ executable: String, _ arguments: [String], cwd: URL) -> CommandOutcome {
        if executable == "/usr/sbin/diskutil", arguments == ["info", "-plist", "/dev/\(device?.bsdName ?? "")"],
           let device,
           let data = try? PropertyListSerialization.data(fromPropertyList: [
               "DeviceIdentifier": device.bsdName, "MediaUUID": device.id
           ], format: .xml, options: 0) {
            targetedInfoNames.append(device.bsdName)
            return .init(exitCode: 0, detail: String(decoding: data, as: UTF8.self))
        }
        return .init(exitCode: 97, detail: "fixture forbids command execution")
    }
}

private final class HESectoriumKeyboardIOSampler: SectoriumDeviceIOCounterSampling, @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    private var holdNext = false
    private let heldSample = DispatchSemaphore(value: 0)
    private let releaseSample = DispatchSemaphore(value: 0)
    var sampledNames: [String] { lock.lock(); defer { lock.unlock() }; return names }
    func holdNextSample() { lock.lock(); holdNext = true; lock.unlock() }
    func waitForHeldSample() -> Bool { heldSample.wait(timeout: .now() + 5) == .success }
    func releaseHeldSample() { releaseSample.signal() }
    func counters(forWholeBSDName bsdName: String, expectedMediaID: UUID) -> SectoriumDeviceIOCounters? {
        lock.lock()
        names.append(bsdName)
        let index = names.count
        let shouldHold = holdNext
        holdNext = false
        lock.unlock()
        if shouldHold { heldSample.signal(); releaseSample.wait() }
        return .init(readBytes: UInt64(index * 1_000), writtenBytes: UInt64(index * 2_000))
    }
}

private final class HESectoriumKeyboardIOProviderSpy: SectoriumIORegistryProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    var requestedNames: [String] { lock.lock(); defer { lock.unlock() }; return names }
    func providerMappings(forWholeBSDName bsdName: String) throws -> [SectoriumIOMediaProviderMapping] {
        lock.lock(); names.append(bsdName); lock.unlock()
        return []
    }
}
