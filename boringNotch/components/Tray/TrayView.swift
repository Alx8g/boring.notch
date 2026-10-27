//
//  TrayView.swift
//  boringNotch
//
//  Other apps' menu bar items, shown inside the open notch, with a live system stats strip underneath.
//  Clicking a tile presses that app's real status item, so its own menu or popover opens.
//

import SwiftUI
import AppKit

struct TrayView: View {
    @EnvironmentObject var vm: BoringViewModel
    @StateObject private var stats = SystemStatsMonitor()
    @State private var items: [TrayMenuBarItem] = []
    @State private var accessibilityGranted = true
    @State private var hasLoaded = false

    private let columns = [GridItem(.adaptive(minimum: 50, maximum: 64), spacing: 6)]

    var body: some View {
        VStack(spacing: 8) {
            tiles
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            StatsStrip(stats: stats)
        }
        .onAppear { stats.start() }
        .onDisappear { stats.stop() }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .accessibilityAuthorizationChanged)) { _ in
            Task { await refresh() }
        }
        .onChange(of: vm.notchState) {
            if vm.notchState == .open { Task { await refresh() } }
        }
    }

    @ViewBuilder
    private var tiles: some View {
        if !accessibilityGranted {
            VStack(spacing: 8) {
                message("Accessibility access is needed to read menu bar items.")
                Button("Grant Access") {
                    XPCHelperClient.shared.requestAccessibilityAuthorization()
                }
            }
        } else if hasLoaded && items.isEmpty {
            message("No menu bar apps found.")
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(items) { item in
                        TrayTile(item: item) { press(item) }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
    }

    private func refresh() async {
        let granted = await XPCHelperClient.shared.isAccessibilityAuthorized()
        let found = granted ? await XPCHelperClient.shared.listMenuBarItems() : []
        await MainActor.run {
            accessibilityGranted = granted
            items = found
            hasLoaded = true
        }
    }

    private func press(_ item: TrayMenuBarItem) {
        // Close the notch first so the app's menu opens clear of it.
        vm.close()
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            _ = await XPCHelperClient.shared.pressMenuBarItem(pid: item.pid, index: item.index)
        }
    }
}

private struct TrayTile: View {
    let item: TrayMenuBarItem
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                Text(item.label)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.14 : 0.07))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(item.appName)
    }

    private var icon: NSImage {
        NSRunningApplication(processIdentifier: item.pid)?.icon
            ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
            ?? NSImage()
    }
}

// MARK: - Stats strip

private struct StatsStrip: View {
    @ObservedObject var stats: SystemStatsMonitor

    var body: some View {
        HStack(spacing: 6) {
            StatTile(title: "CPU", value: percent(stats.cpu), fraction: stats.cpu)
            StatTile(title: "MEMORY", value: percent(stats.memory), fraction: stats.memory)
            StatTile(title: "DISK FREE", value: ByteCountFormatter.string(fromByteCount: stats.diskFreeBytes, countStyle: .decimal))
            StatTile(title: "NETWORK", value: "↓ \(rate(stats.downBytesPerSecond))", secondary: "↑ \(rate(stats.upBytesPerSecond))")
        }
        .padding(.horizontal, 4)
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond < 1_000_000
            ? String(format: "%.0f KB/s", bytesPerSecond / 1000)
            : String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    var fraction: Double? = nil
    var secondary: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let fraction {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(fraction > 0.85 ? Color.orange : Color.white.opacity(0.85))
                            .frame(width: geometry.size.width * min(max(fraction, 0), 1))
                    }
                }
                .frame(height: 3)
            } else if let secondary {
                Text(secondary)
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Color.clear.frame(height: 3)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}
