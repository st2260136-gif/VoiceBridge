import Cocoa
import IOKit.hid

// Only the HID usage values for left and right Alt (Option) are requested.
final class OptionHardware {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault,0)
    private(set) var ready = false
    var receive: ((Int,Bool)->Void)?
    func start() {
        guard !ready else {return}
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey:1, kIOHIDDeviceUsageKey:6] as CFDictionary)
        let opts = [0xe2,0xe6].map { [kIOHIDElementUsagePageKey:7,kIOHIDElementUsageKey:$0] }
        IOHIDManagerSetInputValueMatchingMultiple(manager, opts as CFArray)
        IOHIDManagerRegisterInputValueCallback(manager, {ptr,code,_,value in
            guard code == kIOReturnSuccess, let ptr else {return}
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element)==7 else {return}
            let usage = IOHIDElementGetUsage(element)
            guard usage == 0xe2 || usage == 0xe6 else {return}
            let hw = Unmanaged<OptionHardware>.fromOpaque(ptr).takeUnretainedValue()
            hw.receive?(usage == 0xe2 ? 58:61,IOHIDValueGetIntegerValue(value) != 0)
        },Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager,0)
        ready = result == kIOReturnSuccess
        if !ready { stop() }
    }
    func stop() {
        IOHIDManagerUnscheduleFromRunLoop(manager,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager,0)
        ready = false
    }
}
