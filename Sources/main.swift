// SPDX-License-Identifier: GPL-3.0-or-later
// Focus-without-raise event logic is adapted from sbmpost/AutoRaise.
// https://github.com/sbmpost/AutoRaise

import Cocoa
import ApplicationServices
import Carbon

// macOS 沒有公開的「只聚焦但不提高視窗層級」API。
// 這兩個 SkyLight 函式只用來切換鍵盤焦點，不移動或提高視窗。
@_silgen_name("SLPSPostEventRecordTo")
private func SLPSPostEventRecordTo(
    _ psn: UnsafeMutablePointer<ProcessSerialNumber>,
    _ bytes: UnsafeMutablePointer<UInt8>
) -> CGError

@_silgen_name("_SLPSSetFrontProcessWithOptions")
private func SLPSSetFrontProcessWithOptions(
    _ psn: UnsafeMutablePointer<ProcessSerialNumber>,
    _ windowID: UInt32,
    _ mode: UInt32
) -> CGError

@_silgen_name("GetProcessForPID")
private func LegacyGetProcessForPID(
    _ pid: pid_t,
    _ psn: UnsafeMutablePointer<ProcessSerialNumber>
) -> OSStatus

private let userGeneratedFocusMode: UInt32 = 0x200

private struct WindowTarget: Equatable {
    let pid: pid_t
    let windowID: CGWindowID
    let bounds: CGRect
}

private final class HoverController {
    private var timer: Timer?
    private var enabled = true
    private var candidate: WindowTarget?
    private var candidateSince = Date.distantPast
    private var lastFocused: WindowTarget?

    // 游標需停在同一視窗多久才切換，避免路過時一直跳動。
    private let hoverDelay: TimeInterval = 0.15

    var isEnabled: Bool { enabled }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func toggle() {
        enabled.toggle()
        candidate = nil
    }

    private func tick() {
        guard enabled, AXIsProcessTrusted() else { return }
        guard let target = windowUnderMouse() else {
            candidate = nil
            lastFocused = nil
            return
        }

        if candidate?.windowID != target.windowID {
            candidate = target
            candidateSince = Date()
            return
        }

        guard Date().timeIntervalSince(candidateSince) >= hoverDelay else { return }
        guard lastFocused?.windowID != target.windowID else { return }
        focus(target)
        lastFocused = target
    }

    private func windowUnderMouse() -> WindowTarget? {
        guard let event = CGEvent(source: nil),
              let rawWindows = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]] else {
            return nil
        }

        let point = event.location
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // CGWindowList 的順序是由最前面到最後面。
        for info in rawWindows {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pidNumber = info[kCGWindowOwnerPID as String] as? NSNumber,
                  let idNumber = info[kCGWindowNumber as String] as? NSNumber,
                  let boundsObject = info[kCGWindowBounds as String],
                  let bounds = CGRect(
                    dictionaryRepresentation: boundsObject as! CFDictionary
                  ) else {
                continue
            }

            let pid = pid_t(pidNumber.int32Value)
            guard pid != ownPID,
                  bounds.width > 40,
                  bounds.height > 40,
                  bounds.contains(point) else {
                continue
            }

            return WindowTarget(
                pid: pid,
                windowID: CGWindowID(idNumber.uint32Value),
                bounds: bounds
            )
        }
        return nil
    }

    private func focus(_ target: WindowTarget) {
        var targetPSN = ProcessSerialNumber()
        guard LegacyGetProcessForPID(target.pid, &targetPSN) == noErr else { return }

        // 同一個 App 的兩個視窗切換時，先通知舊視窗失去 key 狀態。
        if let previous = lastFocused,
           previous.pid == target.pid,
           previous.windowID != target.windowID {
            var event = [UInt8](repeating: 0, count: 0xf8)
            event[0x04] = 0xf8
            event[0x08] = 0x0d
            event[0x8a] = 0x02
            writeWindowID(previous.windowID, into: &event)
            postEvent(&event, to: &targetPSN)

            // 某些 App 需要極短間隔才能正確更新 key window。
            usleep(10_000)
            event[0x8a] = 0x01
            writeWindowID(target.windowID, into: &event)
            postEvent(&event, to: &targetPSN)
        }

        _ = SLPSSetFrontProcessWithOptions(
            &targetPSN,
            target.windowID,
            userGeneratedFocusMode
        )
        makeKeyWindow(target.windowID, psn: &targetPSN)
    }

    private func makeKeyWindow(
        _ windowID: CGWindowID,
        psn: inout ProcessSerialNumber
    ) {
        var event = [UInt8](repeating: 0, count: 0xf8)
        event[0x04] = 0xf8
        event[0x3a] = 0x10
        for kind: UInt8 in [0x01, 0x02] {
            event[0x08] = kind
            writeWindowID(windowID, into: &event)
            postEvent(&event, to: &psn)
        }
    }

    private func writeWindowID(
        _ windowID: CGWindowID,
        into event: inout [UInt8]
    ) {
        var value = UInt32(windowID).littleEndian
        withUnsafeBytes(of: &value) { source in
            for index in 0..<MemoryLayout<UInt32>.size {
                event[0x3c + index] = source[index]
            }
        }
    }

    private func postEvent(
        _ event: inout [UInt8],
        to psn: inout ProcessSerialNumber
    ) {
        event.withUnsafeMutableBufferPointer { buffer in
            guard let address = buffer.baseAddress else { return }
            _ = SLPSPostEventRecordTo(&psn, address)
        }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hoverController = HoverController()
    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "HF"
        statusItem.button?.toolTip = "HoverFocus"

        let menu = NSMenu()
        toggleItem = NSMenuItem(
            title: "暫停",
            action: #selector(toggleHoverFocus),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let permissionItem = NSMenuItem(
            title: "開啟輔助使用設定…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permissionItem.target = self
        menu.addItem(permissionItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "結束 HoverFocus",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu

        requestAccessibilityPermission()
        hoverController.start()
    }

    private func requestAccessibilityPermission() {
        let options = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @objc private func toggleHoverFocus() {
        hoverController.toggle()
        toggleItem.title = hoverController.isEnabled ? "暫停" : "啟用"
        statusItem.button?.title = hoverController.isEnabled ? "HF" : "HF–"
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )!
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
