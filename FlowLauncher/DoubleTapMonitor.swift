//
//  DoubleTapMonitor.swift
//  FlowLauncher
//

import AppKit
import Carbon.HIToolbox
import CoreGraphics

final class DoubleTapMonitor {
    private let threshold: TimeInterval = 0.4
    private let onDoubleTap: () -> Bool
    private let onDragKeyDown: (NSEvent) -> Bool

    private var hotkeyState: HotkeyState = .idle
    private var eventTap: CFMachPort?
    private var fallbackMonitors: [Any] = []
    private var isDragging = false
    private(set) var isSelectingDuringDrag = false

    init(onDoubleTap: @escaping () -> Bool, onDragKeyDown: @escaping (NSEvent) -> Bool) {
        self.onDoubleTap = onDoubleTap
        self.onDragKeyDown = onDragKeyDown
        installEventTapIfNeeded()

        if eventTap == nil {
            setupFallbackMonitors()
            CGRequestListenEventAccess()
        }
    }

    isolated deinit {
        if let eventTap {
            CFMachPortInvalidate(eventTap)
        }
        fallbackMonitors.forEach(NSEvent.removeMonitor)
    }

    func installEventTapIfNeeded() {
        guard eventTap == nil, CGPreflightListenEventAccess() else { return }

        let types: [CGEventType] = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .leftMouseUp,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

        // Watch input before AppKit dispatches it to the drag source's tracking loop.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                MainActor.assumeIsolated {
                    if let context {
                        let monitor = Unmanaged<DoubleTapMonitor>.fromOpaque(context).takeUnretainedValue()
                        monitor.handleTapEvent(type, event)
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            return
        }

        fallbackMonitors.forEach(NSEvent.removeMonitor)
        fallbackMonitors.removeAll()
        reset()
        eventTap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func cancelDragSelection() {
        isSelectingDuringDrag = false
    }

    private func handleTapEvent(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            reset()
            isDragging = false
            cancelDragSelection()
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
        case .flagsChanged:
            if let event = NSEvent(cgEvent: event) {
                handleFlagsChanged(event)
            }
        case .leftMouseDragged:
            isDragging = true
        case .leftMouseDown, .leftMouseUp:
            isDragging = false
            cancelDragSelection()
            if type == .leftMouseDown {
                reset()
            }
        case .rightMouseDown, .otherMouseDown:
            cancelDragSelection()
            reset()
        case .keyDown:
            reset()
            guard isSelectingDuringDrag else { return }
            if event.getIntegerValueField(.keyboardEventKeycode) == kVK_Escape {
                isDragging = false
                cancelDragSelection()
            } else if let keyEvent = NSEvent(cgEvent: event), !keyEvent.isARepeat, onDragKeyDown(keyEvent) {
                cancelDragSelection()
            }
        default:
            break
        }
    }

    private func setupFallbackMonitors() {
        let interruption: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let globalFlags = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
        }
        let globalInterruption = NSEvent.addGlobalMonitorForEvents(matching: interruption) { [weak self] _ in
            self?.reset()
        }
        let localFlags = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }
        let localInterruption = NSEvent.addLocalMonitorForEvents(matching: interruption) { [weak self] event in
            self?.reset()
            return event
        }
        fallbackMonitors = [globalFlags, globalInterruption, localFlags, localInterruption].compactMap { $0 }
    }

    private func reset() {
        hotkeyState = .idle
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let currentFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let targetModifier = SettingsManager.shared.hotkeyModifier.modifierFlags

        switch hotkeyState {
        case .idle:
            if currentFlags == targetModifier {
                hotkeyState = .firstPressed(firstPressedTime: ProcessInfo.processInfo.systemUptime)
            } else if !currentFlags.isEmpty {
                reset()
            }
        case .firstPressed(let firstPressedTime):
            if currentFlags == targetModifier {
                if ProcessInfo.processInfo.systemUptime - firstPressedTime < threshold {
                    hotkeyState = .secondPressed(firstPressedTime: firstPressedTime)
                } else {
                    hotkeyState = .firstPressed(firstPressedTime: ProcessInfo.processInfo.systemUptime)
                }
            } else if !currentFlags.isEmpty {
                reset()
            }
        case .secondPressed(let firstPressedTime):
            if currentFlags.isEmpty {
                if ProcessInfo.processInfo.systemUptime - firstPressedTime < threshold {
                    reset()
                    let didShowLauncher = onDoubleTap()
                    isSelectingDuringDrag = didShowLauncher && isDragging
                } else {
                    hotkeyState = .firstPressed(firstPressedTime: ProcessInfo.processInfo.systemUptime)
                }
            } else {
                reset()
            }
        }
    }
}

enum HotkeyState {
    case idle
    case firstPressed(firstPressedTime: TimeInterval)
    case secondPressed(firstPressedTime: TimeInterval)
}
