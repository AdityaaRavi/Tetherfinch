import CoreMediaIO
import Foundation

let demand = CMIOExtensionProperty(rawValue:"4cc_tfdm_glob_0000")
let normal = CMTime(value:1,timescale:30)
let fast = CMTime(value:1,timescale:60)
let clock = CMClockGetHostTimeClock()

final class Endpoint: NSObject, CMIOExtensionStreamSource {
    let sink: Bool
    let formats: [CMIOExtensionStreamFormat]
    var stream: CMIOExtensionStream!
    var users = 0
    var duration: CMTime
    var producer: CMIOExtensionClient?
    weak var destination: Endpoint?
    var timer: DispatchSourceTimer?
    var pending = false
    var last = -1.0

    init(sink: Bool, description: CMFormatDescription) {
        self.sink = sink
        duration = sink ? fast : normal
        formats = [CMIOExtensionStreamFormat(formatDescription: description, maxFrameDuration:normal,
            minFrameDuration:fast,validFrameDurations:[normal,fast])]
        super.init()
        let id = sink ? "A3CADA51-A683-423B-97F9-1A67221D4AB0" : "89D60EB6-01FA-4060-9B33-A31E233F88C7"
        stream = CMIOExtensionStream(localizedName:sink ? "Tetherfinch Feed" : "Tetherfinch Camera",
            streamID:UUID(uuidString:id)!,direction:sink ? .sink : .source,clockType:.hostTime,source:self)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        var keys: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex,.streamFrameDuration]
        if sink { keys.formUnion([.streamSinkBufferQueueSize,.streamSinkBuffersRequiredForStartup]) }
        else { keys.insert(demand) }
        return keys
    }
    var status: CMIOExtensionPropertyState<AnyObject> {
        CMIOExtensionPropertyState(value: (users > 0 ? "live" : "idle") as NSString)
    }
    func streamProperties(forProperties keys:Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let props = CMIOExtensionStreamProperties(dictionary:[:])
        props.activeFormatIndex = 0
        props.frameDuration = duration
        if sink {
            props.sinkBufferQueueSize = 3
            props.sinkBuffersRequiredForStartup = 1
        } else if keys.contains(demand) { props.setPropertyState(status,forProperty:demand) }
        return props
    }
    func setStreamProperties(_ props:CMIOExtensionStreamProperties) throws {
        if let value = props.frameDuration, value == normal || value == fast { duration = value }
    }
    func authorizedToStartStream(for client:CMIOExtensionClient) -> Bool {
        if !sink { return true }
        guard client.signingID == "dev.tetherfinch.mac", producer == nil || producer == client else { return false }
        producer = client
        return true
    }
    func startStream() throws {
        users += 1
        guard users == 1 else { return }
        if !sink { stream.notifyPropertiesChanged([demand:status]); return }
        let ticker = DispatchSource.makeTimerSource(queue:.main)
        ticker.schedule(deadline:.now(),repeating:.milliseconds(5),leeway:.milliseconds(1))
        ticker.setEventHandler { [weak self] in self?.consume() }
        ticker.resume()
        timer = ticker
    }
    func stopStream() throws {
        users = max(0,users-1)
        guard users == 0 else { return }
        if !sink { stream.notifyPropertiesChanged([demand:status]); return }
        timer?.cancel()
        timer = nil
        producer = nil
        pending = false
    }
    func consume() {
        guard !pending, let client = producer, users > 0 else { return }
        pending = true
        stream.consumeSampleBuffer(from:client) { [weak self] sample, sequence, flags, more, _ in
            DispatchQueue.main.async {
                guard let self, self.producer == client else { return }
                self.pending = false
                guard let sample else { return }
                let now = CMClockGetTime(clock)
                let ns = UInt64(CMTimeConvertScale(now,timescale:1_000_000_000,method:.default).value)
                if let out = self.destination, out.users > 0, let image = sample.imageBuffer,
                   CVPixelBufferGetWidth(image) == 1920, CVPixelBufferGetHeight(image) == 1080,
                   CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA {
                    let t = sample.presentationTimeStamp.seconds
                    if out.duration == fast || t - self.last >= 0.026 {
                        self.last = t
                        out.stream.send(sample,discontinuity:flags,hostTimeInNanoseconds:ns)
                    }
                }
                self.stream.notifyScheduledOutputChanged(CMIOExtensionScheduledOutput(sequenceNumber:sequence,hostTimeInNanoseconds:ns))
                if more { self.consume() }
            }
        }
    }
}

final class Camera: NSObject, CMIOExtensionDeviceSource {
    var device: CMIOExtensionDevice!
    let source: Endpoint
    let sink: Endpoint
    override init() {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator:nil,codecType:kCVPixelFormatType_32BGRA,width:1920,height:1080,extensions:nil,formatDescriptionOut:&format)
        source = Endpoint(sink:false,description:format!)
        sink = Endpoint(sink:true,description:format!)
        super.init()
        sink.destination = source
        device = CMIOExtensionDevice(localizedName:"Tetherfinch Camera",deviceID:UUID(uuidString:"F68EB59A-835A-4C49-A760-E0E69B7EFA07")!,legacyDeviceID:nil,source:self)
        try! device.addStream(source.stream)
        try! device.addStream(sink.stream)
    }
    var availableProperties:Set<CMIOExtensionProperty> { [.deviceModel,.deviceTransportType] }
    func deviceProperties(forProperties keys:Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let p = CMIOExtensionDeviceProperties(dictionary:[:])
        p.model = "Tetherfinch USB"
        p.transportType = 0x76697274
        return p
    }
    func setDeviceProperties(_ p:CMIOExtensionDeviceProperties) throws {}
}

final class Provider: NSObject, CMIOExtensionProviderSource {
    let camera = Camera()
    var provider: CMIOExtensionProvider!
    override init() {
        super.init()
        provider = CMIOExtensionProvider(source:self,clientQueue:.main)
        try! provider.addDevice(camera.device)
    }
    var availableProperties:Set<CMIOExtensionProperty> { [.providerManufacturer] }
    func connect(to client:CMIOExtensionClient) throws {}
    func disconnect(from client:CMIOExtensionClient) {}
    func providerProperties(forProperties keys:Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let p = CMIOExtensionProviderProperties(dictionary:[:])
        p.manufacturer = "Tetherfinch"
        return p
    }
    func setProviderProperties(_ p:CMIOExtensionProviderProperties) throws {}
}

let service = Provider()
if CommandLine.arguments.contains("--self-test") {
    let source = service.camera.source
    let sink = service.camera.sink
    precondition(source.formats.count == 1 && source.duration == normal)
    precondition(source.formats[0].formatDescription.dimensions.width == 1920)
    precondition(source.stream.direction == .source && sink.stream.direction == .sink)
    precondition(source.users == 0)
    try source.startStream()
    try source.startStream()
    try source.stopStream()
    precondition(source.users == 1 && source.status.value as? String == "live")
    try source.stopStream()
    precondition(source.users == 0 && source.status.value as? String == "idle")
    print("CMIO device, stream directions and multi-client demand verified")
    exit(0)
}
CMIOExtensionProvider.startService(provider:service.provider)
CFRunLoopRun()
