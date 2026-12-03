import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import Darwin

@MainActor
final class SystemLevelTouchBarItem: NSPopoverTouchBarItem {
    private let read: () -> Float?
    private let write: (Float) -> Void
    private let level = NSSliderTouchBarItem(identifier: .init("com.damgood.RehireBar.level"))

    init(
        identifier: NSTouchBarItem.Identifier, symbol: String, label: String,
        read: @escaping () -> Float?, write: @escaping (Float) -> Void
    ) {
        self.read = read
        self.write = write
        super.init(identifier: identifier)

        customizationLabel = label
        visibilityPriority = .high
        let button = NSButton(title: label, target: self, action: #selector(showPopover(_:)))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            button.image = image
            button.imagePosition = .imageOnly
        }
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: TouchBarLayout.systemControlWidth).isActive = true
        collapsedRepresentation = button

        level.label = label
        level.slider.minValue = 0
        level.slider.maxValue = 1
        level.slider.isContinuous = true
        level.minimumSliderWidth = 180
        level.target = self
        level.action = #selector(adjustLevel)
        popoverTouchBar.templateItems = [level]
        popoverTouchBar.defaultItemIdentifiers = [level.identifier]
    }

    required init?(coder: NSCoder) { nil }

    override func showPopover(_ sender: Any?) {
        let current = read()
        level.slider.isEnabled = current != nil
        if let current { level.doubleValue = Double(current) }
        super.showPopover(sender)
    }

    @objc private func adjustLevel() {
        write(Float(level.doubleValue))
    }
}

@MainActor
struct DisplayBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: GetBrightness, set: SetBrightness)? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { return nil }
        guard let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else {
            dlclose(handle)
            return nil
        }
        return (unsafeBitCast(get, to: GetBrightness.self), unsafeBitCast(set, to: SetBrightness.self))
    }()

    private var builtInDisplay: CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    func read() -> Float? {
        guard let display = builtInDisplay, let functions = Self.functions else { return nil }
        var level: Float = 0
        return functions.get(display, &level) == 0 ? level : nil
    }

    func write(_ level: Float) {
        guard let display = builtInDisplay, let functions = Self.functions else { return }
        _ = functions.set(display, level)
    }
}

@MainActor
struct OutputVolume {
    private var outputDevice: AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    private func volumeAddress(for device: AudioObjectID) -> AudioObjectPropertyAddress? {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            var address = outputAddress(selector)
            var writable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue {
                return address
            }
        }
        return nil
    }

    private func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    func read() -> Float? {
        guard let device = outputDevice, var address = volumeAddress(for: device) else { return nil }
        var level: Float = 0
        var size = UInt32(MemoryLayout.size(ofValue: level))
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &level) == noErr ? level : nil
    }

    func write(_ level: Float) {
        guard let device = outputDevice, var address = volumeAddress(for: device) else { return }
        var value = level
        guard AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value
        ) == noErr, level > 0 else { return }

        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        var unmuted: UInt32 = 0
        _ = AudioObjectSetPropertyData(
            device, &muteAddress, 0, nil, UInt32(MemoryLayout.size(ofValue: unmuted)), &unmuted
        )
    }
}
