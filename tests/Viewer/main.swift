import AVFoundation
import AppKit

class Client: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    var count = 0
    var first = 0.0
    var visible = 0
    let work = DispatchQueue(label:"Viewer")
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        count += 1
        if count == 1 { first = CACurrentMediaTime() }
        if count % 15 == 1 {
            let l = levels(sample.imageBuffer)
            if l.visible { visible += 1 }
            print("Frame",count,l,sample.formatDescription!.dimensions)
        }
    }
    func run() {
        guard let device = AVCaptureDevice(uniqueID:"7626645E-4425-469E-9D8B-97E0FA59AC75") else { print("OBS missing"); exit(2) }
        print("Using",device.localizedName)
        do {
            let input = try AVCaptureDeviceInput(device:device)
            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
            output.setSampleBufferDelegate(self,queue:work)
            guard session.canAddInput(input) else { exit(3) }
            session.addInput(input)
            guard session.canAddOutput(output) else { exit(4) }
            session.addOutput(output)
            session.startRunning()
            work.asyncAfter(deadline:.now()+12) { [self] in
                print("Frame count",count,"visible samples",visible)
                session.stopRunning()
                exit(visible > 5 ? 0 : 5)
            }
        } catch { print(error); exit(6) }
    }
}
let client = Client()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
AVCaptureDevice.requestAccess(for:.video) { allowed in
    guard allowed else { print("Camera permission unavailable"); exit(7) }
    client.work.async { client.run() }
}
app.run()
