import SwiftUI
import AVKit

final class FloatPanel: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, AVPictureInPictureControllerDelegate {
    let layer = AVSampleBufferDisplayLayer()
    private var pip: AVPictureInPictureController?
    private var timer: Timer?
    private var paused = false
    var report: (String) -> Void = { _ in }
    var pages = [["余量窗", "请选择平台并配置"]] { didSet { index = index % max(1,pages.count); draw() } }
    var options = Options()
    private var ticks = 0
    var percentages: [[Int?]] = []
    private var index = 0
    func start() {
        guard AVPictureInPictureController.isPictureInPictureSupported(), layer.superlayer != nil else { report("设备不支持或预览尚未就绪"); return }
        do {
            let a = AVAudioSession.sharedInstance()
            try a.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers]); try a.setActive(true)
        } catch { report("音频会话启动失败"); return }
        if pip == nil {
            pip = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
            pip?.delegate = self; pip?.requiresLinearPlayback = true
        }
        paused = false; draw()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.6) { [weak self] in
            guard let self = self else { return }
            if self.pip?.isPictureInPicturePossible == true { self.pip?.startPictureInPicture() }
            else { self.stop(); self.report("画中画未就绪，请保持预览可见再试") }
        }
    }
    private func stop() {
        timer?.invalidate(); timer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        report("画中画已开启")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let s = self, !s.paused else { return }
            s.ticks += 1
            if s.ticks >= s.options.interval { s.ticks = 0; s.index += 1; s.draw() }
        }
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { stop(); report("") }
    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) { stop(); report("系统未能开启画中画") }
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) { paused = !playing; controller.invalidatePlaybackState() }
    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { paused }
    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange { CMTimeRange(start:.zero,duration:.positiveInfinity) }
    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completionHandler: @escaping () -> Void) { completionHandler() }
    func draw() {
        guard !pages.isEmpty else { return }
        let lines = pages[index % pages.count]
        var p: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 960, 400, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as NSDictionary] as CFDictionary,&p) == 0, let pixel = p else { return }
        CVPixelBufferLockBaseAddress(pixel,[])
        guard let ctx = CGContext(data:CVPixelBufferGetBaseAddress(pixel),width:960,height:400,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { CVPixelBufferUnlockBaseAddress(pixel,[]); return }
        ctx.translateBy(x:0,y:400); ctx.scaleBy(x:1,y:-1); UIGraphicsPushContext(ctx)
        UIColor(red:0.035,green:0.07,blue:0.13,alpha:1).setFill(); UIRectFill(CGRect(x:0,y:0,width:960,height:400))
        for (i,s) in lines.prefix(3).enumerated() {
            let font = UIFont.monospacedDigitSystemFont(ofSize:i == 0 ? 43 : (options.style == 0 ? 77 : 62),weight:.semibold)
            let size = (s as NSString).size(withAttributes:[.font:font])
            let scaled = font.withSize(font.pointSize * min(1,880/max(1,size.width)))
            (s as NSString).draw(at:CGPoint(x:40,y:CGFloat([24,103,238][i])),withAttributes:[.font:scaled,.foregroundColor:i == 0 ? options.accent : UIColor.white])
            let page = index % pages.count
            if options.style != 0, i > 0, percentages.indices.contains(page), percentages[page].indices.contains(i-1), let p = percentages[page][i-1] {
                let track = CGRect(x:40,y:i == 1 ? 190 : 325,width:880,height:17)
                UIColor.white.withAlphaComponent(0.18).setFill()
                UIBezierPath(roundedRect:track,cornerRadius:8.5).fill()
                if p > 0 {
                    var fill = track
                    fill.size.width *= CGFloat(min(p,100)) / 100
                    (p <= options.threshold ? UIColor.systemOrange : options.accent).setFill()
                    UIBezierPath(roundedRect:fill,cornerRadius:min(8.5,fill.width/2)).fill()
                }
            }
        }
        UIGraphicsPopContext(); CVPixelBufferUnlockBaseAddress(pixel,[])
        var fmt: CMVideoFormatDescription?; var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration:.invalid,presentationTimeStamp:CMClockGetTime(CMClockGetHostTimeClock()),decodeTimeStamp:.invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator:nil,imageBuffer:pixel,formatDescriptionOut:&fmt) == 0, let f = fmt,
              CMSampleBufferCreateReadyWithImageBuffer(allocator:nil,imageBuffer:pixel,formatDescription:f,sampleTiming:&timing,sampleBufferOut:&sample) == 0, let frame = sample else { return }
        if let arr = CMSampleBufferGetSampleAttachmentsArray(frame,createIfNecessary:true) as? [NSMutableDictionary] { arr.first?[kCMSampleAttachmentKey_DisplayImmediately as String] = true }
        if layer.status == .failed { layer.flush() }; layer.enqueue(frame)
    }
}
final class Surface: UIView {
    override func layoutSubviews() { super.layoutSubviews(); layer.sublayers?.first?.frame = bounds }
}
struct Preview: UIViewRepresentable {
    let panel: FloatPanel
    func makeUIView(context: Context) -> Surface { let v = Surface(); v.layer.addSublayer(panel.layer); panel.draw(); return v }
    func updateUIView(_ uiView: Surface, context: Context) {}
}
