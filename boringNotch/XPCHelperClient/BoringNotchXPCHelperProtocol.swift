//
//  BoringNotchXPCHelperProtocol.swift
//  BoringNotchXPCHelper
//
//  Created by Alexander on 2025-11-16.
//

import Foundation

/// The protocol that this service will vend as its API. This protocol will also need to be visible to the process hosting the service.
@objc protocol BoringNotchXPCHelperProtocol {
    func isAccessibilityAuthorized(with reply: @escaping (Bool) -> Void)
    func requestAccessibilityAuthorization()
    func ensureAccessibilityAuthorization(_ promptIfNeeded: Bool, with reply: @escaping (Bool) -> Void)
    // Keyboard backlight / CoreBrightness access (performed by the helper)
    func isKeyboardBrightnessAvailable(with reply: @escaping (Bool) -> Void)
    func currentKeyboardBrightness(with reply: @escaping (NSNumber?) -> Void)
    func setKeyboardBrightness(_ value: Float, with reply: @escaping (Bool) -> Void)
    // Screen brightness access (performed by the helper)
    func isScreenBrightnessAvailable(with reply: @escaping (Bool) -> Void)
    func currentScreenBrightness(with reply: @escaping (NSNumber?) -> Void)
    func setScreenBrightness(_ value: Float, with reply: @escaping (Bool) -> Void)
    // Menu bar items (Tray): other apps' status items, read and pressed through Accessibility (performed by the helper)
    func listMenuBarItems(with reply: @escaping (Data?) -> Void)
    func pressMenuBarItem(pid: Int32, index: Int, with reply: @escaping (Bool) -> Void)
}

/// One status item in another app's menu bar extras. Encoded as JSON across the XPC boundary.
struct TrayMenuBarItem: Codable, Identifiable, Hashable {
    let pid: Int32
    /// Position among that app's status items, used to find the same item again when pressing.
    let index: Int
    let bundleID: String
    let appName: String
    /// The item's own title when it has one, otherwise the app name.
    let label: String
    var id: String { "\(pid):\(index)" }
}

