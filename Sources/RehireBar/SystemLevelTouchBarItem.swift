import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import Darwin

@MainActor
enum SystemLevel: String, CaseIterable {
    case brightness, volume

    var buttonIdentifier: NSTouchBarItem.Identifier {
        switch self {
        case .brightness: TouchBarLayout.brightnessIdentifier
        case .volume: TouchBarLayout.volumeIdentifier
        }
    }

    var sliderIdentifier: NSTouchBarItem.Identifier {
        .init(buttonIdentifier.rawValue + ".slider")
    }

    var label: String {
        switch self {
        case .brightness: "亮度"
        case .volume: "音量"
        }
    }

    var symbol: String {
        switch self {
        case .brightness: "sun.max"
        case .volume: "speaker.wave.2"
        }
    }

    func makeSlider() -> SystemLevelSliderItem {
        switch self {
        case .brightness:
            let display = DisplayBrightness()
            return SystemLevelSliderItem(control: self, read: display.read, write: display.write)
        case .volume:
            let output = OutputVolume()
            return SystemLevelSliderItem(control: self, read: output.read, write: output.write)
        }
    }
}

@MainActor
final class SystemLevelSliderItem: NSSliderTouchBarItem {
    private let read: () -> Float?
    private let write: (Float) -> Void

    init(
        control: SystemLevel,
        read: @escaping () -> Float?, write: @escaping (Float) -> Void
    ) {
        self.read = read
        self.write = write
        super.init(identifier: control.sliderIdentifier)

        customizationLabel = control.label
        label = control.label
        visibilityPriority = .high
        slider.cell = TrackOnlySliderCell()
        slider.minValue = 0
        slider.maxValue = 1
        slider.trackFillColor = .systemBlue
        slider.isContinuous = true
        minimumSliderWidth = 136
        maximumSliderWidth = TouchBarLayout.systemSliderWidth
        target = self
        action = #selector(adjustLevel)
        // Replacing the cell drops the slider's own action wiring.
        slider.target = self
        slider.action = #selector(adjustLevel)
    }

    required init?(coder: NSCoder) { nil }

    func refreshLevel() {
        let current = read()
        slider.isEnabled = current != nil
        if let current { doubleValue = Double(current) }
    }

    @objc private func adjustLevel() {
        write(slider.floatValue)
    }
}

private final class TrackOnlySliderCell: NSSliderCell {
    override func drawKnob() {}
    override func drawKnob(_ knobRect: NSRect) {}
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
