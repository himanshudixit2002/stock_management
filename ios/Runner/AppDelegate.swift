import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var shopMedia: ShopMedia?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    shopMedia = ShopMedia(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// Pictures and sound out of a video the shopkeeper filmed.
///
/// The other half is lib/services/shop_scan/shop_media_device.dart. Work runs
/// on one background queue: decoding a frame takes long enough to stall the
/// screen.
final class ShopMedia {
  private let queue = DispatchQueue(label: "smartshelfkart.shop_media", qos: .userInitiated)

  init(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "smartshelfkart/shop_media", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String
      else {
        result(FlutterError(code: "media", message: "path", details: nil))
        return
      }
      self.queue.async {
        self.answer(call.method, path: path, arguments) { value in
          DispatchQueue.main.async { result(value) }
        }
      }
    }
  }

  private func answer(
    _ method: String, path: String, _ arguments: [String: Any], done: @escaping (Any?) -> Void
  ) {
    let video = AVURLAsset(url: URL(fileURLWithPath: path))
    func number(_ name: String) -> Int { (arguments[name] as? NSNumber)?.intValue ?? 0 }

    switch method {
    case "length":
      let seconds = CMTimeGetSeconds(video.duration)
      let hasPicture = !video.tracks(withMediaType: .video).isEmpty
      done(seconds.isFinite && hasPicture ? Int(seconds * 1000) : 0)
    case "thumbs":
      let frames = generator(video, side: number("width"))
      let moments = arguments["at"] as? [NSNumber] ?? []
      done(moments.map { thumb(frames, at: $0.intValue) ?? NSNull() })
    case "photo":
      let frames = generator(video, side: number("side"))
      let quality = CGFloat(number("quality")) / 100
      let picture = image(frames, at: number("at"))
        .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: quality) }
      done(picture.map { FlutterStandardTypedData(bytes: $0) })
    case "sound":
      sound(video, from: number("from"), to: number("to"), done: done)
    default:
      done(FlutterMethodNotImplemented)
    }
  }

  private func generator(_ video: AVAsset, side: Int) -> AVAssetImageGenerator {
    let frames = AVAssetImageGenerator(asset: video)
    // Videos are stored sideways with a note saying which way is up.
    frames.appliesPreferredTrackTransform = true
    frames.maximumSize = CGSize(width: side, height: side)
    let near = CMTime(value: 60, timescale: 1000)
    frames.requestedTimeToleranceBefore = near
    frames.requestedTimeToleranceAfter = near
    return frames
  }

  private func image(_ frames: AVAssetImageGenerator, at ms: Int) -> CGImage? {
    try? frames.copyCGImage(at: CMTime(value: CMTimeValue(ms), timescale: 1000), actualTime: nil)
  }

  private func thumb(_ frames: AVAssetImageGenerator, at ms: Int) -> Any? {
    guard let picture = image(frames, at: ms) else { return nil }
    let (width, height) = (picture.width, picture.height)
    var pixels = Data(count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    return [
      "pixels": FlutterStandardTypedData(bytes: pixels), "width": width, "height": height,
    ] as [String: Any]
  }

  private func sound(_ video: AVAsset, from: Int, to: Int, done: @escaping (Any?) -> Void) {
    guard !video.tracks(withMediaType: .audio).isEmpty,
      let export = AVAssetExportSession(asset: video, presetName: AVAssetExportPresetAppleM4A)
    else {
      done(nil)
      return
    }
    let clip = FileManager.default.temporaryDirectory
      .appendingPathComponent("walk-\(UUID().uuidString).m4a")
    export.outputURL = clip
    export.outputFileType = .m4a
    export.timeRange = CMTimeRange(
      start: CMTime(value: CMTimeValue(from), timescale: 1000),
      end: CMTime(value: CMTimeValue(to), timescale: 1000))
    export.exportAsynchronously {
      let data = export.status == .completed ? try? Data(contentsOf: clip) : nil
      try? FileManager.default.removeItem(at: clip)
      done(data.map { FlutterStandardTypedData(bytes: $0) })
    }
  }
}
