import CoreImage

// Red on the left and blue on the right make rotation direction and mirroring observable.
let red = CIImage(color:CIColor(red:1,green:0,blue:0)).cropped(to:CGRect(x:0,y:0,width:960,height:1080))
let blue = CIImage(color:CIColor(red:0,green:0,blue:1)).cropped(to:Framing.canvas)
let chart = red.composited(over:blue)
let context = CIContext()
var framing = Framing()
func pixel(_ x:Int,_ y:Int)->[UInt8] {
    var bytes = [UInt8](repeating:0,count:4)
    context.render(framing.compose(chart),toBitmap:&bytes,rowBytes:4,bounds:CGRect(x:x,y:y,width:1,height:1),
                   format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
    return bytes
}
precondition(pixel(100,500)[0] > 240)
framing.mirror = true
precondition(pixel(100,500)[2] > 240)
framing.mirror = false
framing.turn = 1
framing.fit = true
precondition(pixel(960,930)[0] > 240 && pixel(960,150)[2] > 240)
precondition(pixel(100,100) == [0,0,0,255])
framing.fit = false
framing.turn = 0
framing.aspect = "1:1"
framing.x = 1
precondition(pixel(800,500)[2] > 240)
framing.x = -1
precondition(pixel(1100,500)[0] > 240)
for ratio in Framing.ratios {
    framing.aspect = ratio
    for turn in 0..<4 {
        framing.turn = turn
        precondition(framing.compose(chart).extent == Framing.canvas)
    }
}
print("Framing checks passed")
