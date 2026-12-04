import AudioToolbox
import CoreAudio
import Foundation

/// Reads and sets the volume and mute of the Mac's current default output, and
/// reports every change, including ones made with the Mac's own volume keys.
///
/// Spike V1 (2026-12-04) showed the App Sandbox allows this without any extra
/// entitlement. Some outputs, such as the Scarlett Solo USB interface, expose no
/// volume at all; they report `adjustable == false` and the iPad greys its
/// slider, because nothing on the Mac can set them.
@MainActor
final class CoreAudioOutputVolume: OutputVolumeControlling {
    /// Called on the main actor whenever the output, its volume or its mute changes.
    var onChange: (@MainActor () -> Void)?

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var defaultOutputListener: AudioObjectPropertyListenerBlock?

    init() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followDefaultOutput() }
        }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener) == noErr {
            defaultOutputListener = listener
        }
        followDefaultOutput()
    }

    func currentState() -> VolumeState {
        guard device != kAudioObjectUnknown else { return .unavailable }
        var volume = Self.volumeAddress
        var mute = Self.muteAddress
        let adjustable = Self.isSettable(device, &volume)
        let canMute = Self.isSettable(device, &mute)
        return VolumeState(
            adjustable: adjustable,
            level: adjustable ? Self.read(Float32.self, device, &volume) ?? 0 : 0,
            muted: canMute ? (Self.read(UInt32.self, device, &mute) ?? 0) != 0 : false,
            canMute: canMute
        )
    }

    func setLevel(_ level: Float) {
        var volume = Self.volumeAddress
        guard Self.isSettable(device, &volume) else { return }
        var value = Float32(level)
        AudioObjectSetPropertyData(device, &volume, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        // Like the Mac's own volume keys: raising the volume ends a mute.
        if level > 0, currentState().muted { setMuted(false) }
    }

    func setMuted(_ muted: Bool) {
        var mute = Self.muteAddress
        guard Self.isSettable(device, &mute) else { return }
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// Moves the volume and mute listeners to whichever output is now the default.
    private func followDefaultOutput() {
        removeDeviceListeners()
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        device = Self.read(AudioObjectID.self, AudioObjectID(kAudioObjectSystemObject), &address)
            ?? AudioObjectID(kAudioObjectUnknown)
        if device != kAudioObjectUnknown {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
            var volume = Self.volumeAddress
            var mute = Self.muteAddress
            if AudioObjectHasProperty(device, &volume) {
                AudioObjectAddPropertyListenerBlock(device, &volume, .main, listener)
            }
            if AudioObjectHasProperty(device, &mute) {
                AudioObjectAddPropertyListenerBlock(device, &mute, .main, listener)
            }
            deviceListener = listener
        }
        onChange?()
    }

    private func removeDeviceListeners() {
        guard let listener = deviceListener, device != kAudioObjectUnknown else { return }
        var volume = Self.volumeAddress
        var mute = Self.muteAddress
        AudioObjectRemovePropertyListenerBlock(device, &volume, .main, listener)
        AudioObjectRemovePropertyListenerBlock(device, &mute, .main, listener)
        deviceListener = nil
    }

    // MARK: - CoreAudio helpers

    private static let volumeAddress = address(
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput
    )
    private static let muteAddress = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ object: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        guard object != kAudioObjectUnknown, AudioObjectHasProperty(object, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }

    private static func read<T>(_ type: T.Type, _ object: AudioObjectID,
                                _ address: inout AudioObjectPropertyAddress) -> T? {
        guard object != kAudioObjectUnknown, AudioObjectHasProperty(object, &address) else { return nil }
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }
}
