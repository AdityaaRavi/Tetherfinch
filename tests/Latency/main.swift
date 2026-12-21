import AppKit
import AVFoundation

// A slow, central gray step. Store timing and aggregate luminance only.
HostLease.acquire()
let optical = CommandLine.arguments.contains("--optical")
let app = NSApplication.shared
let screen = NSScreen.main!.frame
let rect = CGRect(x:screen.midX-screen.width*0.32,y:screen.midY-screen.height*0.34,
                  width:screen.width*0.64,height:screen.height*0.68)
let window = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
func patch(_ high:Bool) {
    window.backgroundColor = NSColor(white:high ? 0.83 : 0.19,alpha:1)
    window.display()
    CATransaction.flush()
}
func now() -> Double { CACurrentMediaTime() }
func center(_ image:CVPixelBuffer) -> Double {
    CVPixelBufferLockBaseAddress(image,.readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image,.readOnly) }
    let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
    let planar = CVPixelBufferIsPlanar(image)
    let start = (planar ? CVPixelBufferGetBaseAddressOfPlane(image,0) : CVPixelBufferGetBaseAddress(image))!.assumingMemoryBound(to:UInt8.self)
    let strideY = planar ? CVPixelBufferGetBytesPerRowOfPlane(image,0) : CVPixelBufferGetBytesPerRow(image)
    var sum = 0
    for row in -10...10 {
        for x in -10...10 {
            sum += Int(start[(h/2+row*3)*strideY+(w/2+x*3)*(planar ? 1:4)+(planar ? 0:1)])
        }
    }
    return Double(sum)/441
}

func test() throws {
    let receiver = try Receiver(port:0)
    defer { receiver.stop() }
    print(try receiver.hello())
    receiver.send("start")
    let pipeline = try PicturePipeline()
    print("Processor",pipeline.processor)
    let looks = [Lighting(),Lighting.examples[0].1,Lighting.examples[1].1]
    var index = 0, phase = -1
    var lastChange = 0.0
    var previous = 0.0
    var nextChange = Double.infinity
    let layout = Framing()
    let start = now()
    while true {
        guard let sample = try receiver.next() else { continue }
        let arrival = now()
        try autoreleasepool {
            guard let image = try pipeline.decode(sample) else { throw Failure.malformed }
            if index == 0 { print("Dimensions",CVPixelBufferGetWidth(image),CVPixelBufferGetHeight(image)) }
            if index < 60 {
                guard try pipeline.render(image,sample.presentationTimeStamp,layout,looks[index%3]) != nil else { throw Failure.disconnected }
                if index == 59 { nextChange = now() }
            } else if optical {
                if arrival >= nextChange {
                    phase += 1
                    DispatchQueue.main.sync {
                        lastChange = now()
                        patch(phase%2 == 0)
                    }
                    nextChange = lastChange + [0.61,0.76,0.71,0.67,0.83][phase%5]
                }
                let mode = [0,2,2,0][phase%4]
                guard let result = try pipeline.render(image,sample.presentationTimeStamp,layout,looks[mode]) else { throw Failure.disconnected }
                let t = now()
                print("step",phase,mode,(t-lastChange)*1000,center(image),center(result.imageBuffer!),pipeline.renderMS)
            } else {
                let decoded = now()
                var ms = [Double](repeating:0,count:3)
                let order = [[0,1,2],[2,1,0],[1,2,0],[0,2,1],[2,0,1],[1,0,2]][index%6]
                for i in order {
                    guard let rendered = try pipeline.render(image,sample.presentationTimeStamp,layout,looks[i]) else { throw Failure.disconnected }
                    ms[i] = pipeline.renderMS
                    if index%60 == 0 { print("check",index,i,levels(rendered.imageBuffer)) }
                }
                print("pair",index,(arrival-previous)*1000,(decoded-arrival)*1000,ms[0],ms[1],ms[2])
            }
        }
        previous = arrival
        index += 1
        if optical ? phase == 36 : index >= 420 { break }
        if now()-start > 75 { throw Failure.disconnected }
    }
    print("Done",index)
}
if optical {
    patch(false)
    window.level = .floating
    window.orderFrontRegardless()
}
DispatchQueue.global(qos:.userInitiated).async {
    do { try test(); exit(0) } catch { print("Error",error); exit(1) }
}
app.run()
