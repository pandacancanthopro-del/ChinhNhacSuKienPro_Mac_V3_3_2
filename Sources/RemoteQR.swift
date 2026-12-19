import CoreImage
import CoreGraphics
import Foundation

enum RemoteQR {
    // Pixel-perfect modules and four white modules of quiet zone. No AppKit drawing
    // closure and no deprecated NSRectFill call, for older/newer Swift SDKs.
    static func image(_ value:String)->CGImage? {
        guard let filter=CIFilter(name:"CIQRCodeGenerator") else{return nil}
        filter.setValue(Data(value.utf8),forKey:"inputMessage")
        filter.setValue("M",forKey:"inputCorrectionLevel")
        guard let code=filter.outputImage else{return nil}
        let size=code.extent.integral.size
        guard size.width>0,size.height>0 else{return nil}
        let border:CGFloat=4
        let extent=CGRect(x:0,y:0,width:size.width+border*2,height:size.height+border*2)
        let white=CIImage(color:CIColor(red:1,green:1,blue:1,alpha:1)).cropped(to:extent)
        let shifted=code.transformed(by:CGAffineTransform(translationX:border-code.extent.minX,y:border-code.extent.minY))
        let full=shifted.composited(over:white).cropped(to:extent)
        let zoom=max(1,floor(228/max(extent.width,extent.height)))
        let scaled=full.transformed(by:CGAffineTransform(scaleX:zoom,y:zoom))
        return CIContext(options:[.useSoftwareRenderer:true]).createCGImage(scaled,from:scaled.extent.integral)
    }
    static func selfTest()->Bool {
        guard let output=image("http://192.168.1.2:8765/?pair="+String(repeating:"A",count:48)) else{return false}
        return output.width==output.height && output.width>=100 && output.width<=228
    }
}
