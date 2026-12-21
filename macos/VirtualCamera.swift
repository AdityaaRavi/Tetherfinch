import CoreMediaIO
import Foundation

import SystemExtensions

// Native demand excludes our own feed. OBS only reports device-wide activity.
final class VirtualCamera {
    private(set) var obs = false
    static let nativeID = "F68EB59A-835A-4C49-A760-E0E69B7EFA07"
    static let obsID = "7626645E-4425-469E-9D8B-97E0FA59AC75"
    private var device: CMIODeviceID = 0
    private var source: CMIOStreamID = 0
    private var sink: CMIOStreamID = 0
    private var format:CMVideoFormatDescription?
    private var queue: CMSimpleQueue?
    private let demandKey: UInt32 = 0x6c62646d // lbdm
    private func address(_ selector: UInt32, _ scope: UInt32 = UInt32(kCMIOObjectPropertyScopeGlobal)) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector:selector,mScope:scope,mElement:0)
    }
    private func ids(_ object:UInt32,_ selector:UInt32,_ scope:UInt32 = UInt32(kCMIOObjectPropertyScopeGlobal)) -> [UInt32] {
        var key = address(selector,scope), size:UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object,&key,0,nil,&size) == 0, size >= 4 else { return [] }
        var values = [UInt32](repeating:0,count:Int(size)/4)
        var used:UInt32 = 0
        guard CMIOObjectGetPropertyData(object,&key,0,nil,size,&used,&values) == 0 else { return [] }
        return Array(values.prefix(Int(used)/4))
    }
    private func string(_ object:UInt32,_ selector:UInt32) -> String? {
        var key = address(selector)
        var value: Unmanaged<CFString>?
        var used:UInt32 = 0
        guard CMIOObjectHasProperty(object,&key),
              CMIOObjectGetPropertyData(object,&key,0,nil,UInt32(MemoryLayout.size(ofValue:value)),&used,&value) == 0,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }
    func demand() -> Bool? {
        if source == 0 {
            let devices = ids(UInt32(kCMIOObjectSystemObject),UInt32(kCMIOHardwarePropertyDevices))
            for uid in [Self.nativeID, Self.obsID] {
                guard let candidate = devices.first(where: {
                    string($0,UInt32(kCMIODevicePropertyDeviceUID))?.uppercased() == uid
                }) else { continue }
                let streams = ids(candidate, UInt32(kCMIODevicePropertyStreams))
                guard streams.count == 2 else { continue }
                device = candidate
                source = streams[0]
                sink = streams[1]
                obs = uid == Self.obsID
                break
            }
        }
        guard source != 0 else { return nil }
        if obs {
            guard let active = ids(device,UInt32(kCMIODevicePropertyDeviceIsRunningSomewhere)).first else {
                close()
                source = 0
                return nil
            }
            return active != 0
        }
        guard let state = string(source,demandKey), ["live","idle"].contains(state) else {
            close()
            source = 0
            return nil
        }
        return state == "live"
    }
    func probe() {
        guard let live = demand() else { print("Camera unavailable"); exit(2) }
        print("Camera",obs ? "OBS" : "LensBridge","active",live,"streams",source,sink)
    }

    private var lastCheck = 0.0
    private(set) var noViewer = false
    func publish(_ sample:CMSampleBuffer, automatic:Bool) -> Bool {
        noViewer = false
        let now = ProcessInfo.processInfo.systemUptime
        if queue == nil { lastCheck = now }
        if obs && automatic && now - lastCheck >= 3 {
            lastCheck = now
            close()
            // macOS counts our own sink. Give CMIO one millisecond to update its
            // device flag between frames, then reconnect only if a reader remains.
            usleep(1000)
            if demand() != true { noViewer = true; return true }
        }
        if queue == nil {
            var result:Unmanaged<CMSimpleQueue>?
            guard CMIOStreamCopyBufferQueue(sink,{_,_,_ in},nil,&result) == 0, let result else { return false }
            let buffer = result.takeRetainedValue()
            guard CMIODeviceStartStream(device,sink) == 0 else { return false }
            queue = buffer
        }
        guard let queue, CMSimpleQueueGetCount(queue) < CMSimpleQueueGetCapacity(queue) else { return true }
        // Keep the preview renderer’s attachments out of CMIO serialization.
        guard let image = sample.imageBuffer else { return false }
        if format == nil {
            guard CMVideoFormatDescriptionCreate(allocator:nil,codecType:kCVPixelFormatType_32BGRA,
                width:1920,height:1080,extensions:nil,formatDescriptionOut:&format) == 0 else { return false }
        }
        var timing = CMSampleTimingInfo(duration:CMTime(value:1,timescale:30),
            presentationTimeStamp:CMClockGetTime(CMClockGetHostTimeClock()),decodeTimeStamp:.invalid)
        var outgoing:CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator:nil,imageBuffer:image,formatDescription:format!,
                sampleTiming:&timing,sampleBufferOut:&outgoing) == 0, let outgoing else { return false }
        let retained = Unmanaged.passRetained(outgoing)
        if CMSimpleQueueEnqueue(queue,element:retained.toOpaque()) != 0 { retained.release(); return false }
        return true
    }
    func close() {
        if queue != nil { CMIODeviceStopStream(device,sink); queue = nil }
    }
    deinit { close() }
}

final class Installer: NSObject, OSSystemExtensionRequestDelegate {
    var status: (String)->Void = { _ in }
    func activate() {
        let r = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier:"dev.lensbridge.mac.camera",queue:.main)
        r.delegate = self
        OSSystemExtensionManager.shared.submitRequest(r)
    }
    func request(_ request:OSSystemExtensionRequest,actionForReplacingExtension current:OSSystemExtensionProperties,
                 withExtension ext:OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }
    func requestNeedsUserApproval(_ request:OSSystemExtensionRequest) { status("Approve LensBridge in System Settings") }
    func request(_ request:OSSystemExtensionRequest,didFinishWithResult result:OSSystemExtensionRequest.Result) {
        status(result == .completed ? "Activated" : "Restart Mac to finish")
    }
    func request(_ request:OSSystemExtensionRequest,didFailWithError error:Error) { status(error.localizedDescription) }
}
