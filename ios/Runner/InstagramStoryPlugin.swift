import AVFoundation
import Flutter
import UIKit

/// Instagram Stories: builds the optional background video and hands
/// background (still PNG or MP4) + sticker PNG over the pasteboard.
final class InstagramStoryPlugin: NSObject, FlutterPlugin {
  private static let storiesScheme = "instagram-stories://share"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "nazrin/instagram_story",
      binaryMessenger: registrar.messenger()
    )
    let instance = InstagramStoryPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      guard let url = URL(string: Self.storiesScheme) else {
        result(false)
        return
      }
      result(UIApplication.shared.canOpenURL(url))
    case "makeVideo":
      makeVideo(arguments: call.arguments, result: result)
    case "share":
      share(arguments: call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func makeVideo(arguments: Any?, result: @escaping FlutterResult) {
    guard
      let args = arguments as? [String: Any],
      let background = args["background"] as? FlutterStandardTypedData,
      let audioPath = args["audioPath"] as? String,
      let outPath = args["outPath"] as? String
    else {
      result(FlutterError(code: "bad_args", message: "background, audioPath, outPath required", details: nil))
      return
    }
    let startMs = (args["startMs"] as? NSNumber)?.doubleValue ?? 0
    let lengthMs = (args["lengthMs"] as? NSNumber)?.doubleValue ?? 10_000

    let audioURL: URL
    if audioPath.hasPrefix("/") {
      audioURL = URL(fileURLWithPath: audioPath)
    } else if let url = URL(string: audioPath) {
      audioURL = url
    } else {
      result(FlutterError(code: "bad_audio", message: "invalid audio path", details: nil))
      return
    }

    StoryVideoWriter.make(
      backgroundPNG: background.data,
      audioURL: audioURL,
      start: startMs / 1000,
      length: lengthMs / 1000,
      outURL: URL(fileURLWithPath: outPath)
    ) { error in
      DispatchQueue.main.async {
        if let error {
          result(FlutterError(code: "video_failed", message: error, details: nil))
        } else {
          result(true)
        }
      }
    }
  }

  private func share(arguments: Any?, result: @escaping FlutterResult) {
    guard
      let args = arguments as? [String: Any],
      let appId = (args["appId"] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !appId.isEmpty,
      let background = args["background"] as? FlutterStandardTypedData,
      let sticker = args["sticker"] as? FlutterStandardTypedData
    else {
      result(
        FlutterError(
          code: "bad_args",
          message: "appId, background and sticker required",
          details: nil
        )
      )
      return
    }

    var components = URLComponents(string: Self.storiesScheme)
    components?.queryItems = [URLQueryItem(name: "source_application", value: appId)]
    guard let url = components?.url, UIApplication.shared.canOpenURL(url) else {
      result(
        FlutterError(
          code: "instagram_missing",
          message: "Instagram is not installed",
          details: nil
        )
      )
      return
    }

    var item: [String: Any] = ["com.instagram.sharedSticker.stickerImage": sticker.data]
    if let videoPath = args["videoPath"] as? String,
      let video = try? Data(contentsOf: URL(fileURLWithPath: videoPath)),
      !video.isEmpty
    {
      item["com.instagram.sharedSticker.backgroundVideo"] = video
    } else {
      item["com.instagram.sharedSticker.backgroundImage"] = background.data
    }
    UIPasteboard.general.setItems(
      [item],
      options: [.expirationDate: Date().addingTimeInterval(60 * 5)]
    )
    UIApplication.shared.open(url, options: [:]) { opened in
      result(opened)
    }
  }
}

/// Encodes a still image + an audio range into an H.264/AAC MP4.
private enum StoryVideoWriter {
  private static let fps: Int32 = 30

  /// [completion] receives nil on success, otherwise an error description.
  static func make(
    backgroundPNG: Data,
    audioURL: URL,
    start: Double,
    length: Double,
    outURL: URL,
    completion: @escaping (String?) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try write(
          backgroundPNG: backgroundPNG,
          audioURL: audioURL,
          start: start,
          length: length,
          outURL: outURL,
          completion: completion
        )
      } catch {
        completion(error.localizedDescription)
      }
    }
  }

  private static func write(
    backgroundPNG: Data,
    audioURL: URL,
    start: Double,
    length: Double,
    outURL: URL,
    completion: @escaping (String?) -> Void
  ) throws {
    guard let image = UIImage(data: backgroundPNG)?.cgImage,
      let pixelBuffer = pixelBuffer(from: image)
    else {
      completion("background image")
      return
    }

    let asset = AVURLAsset(url: audioURL)
    guard let audioTrack = asset.tracks(withMediaType: .audio).first else {
      completion("no audio track (\(audioURL.pathExtension))")
      return
    }
    let total = CMTimeGetSeconds(asset.duration)
    var clipStart = max(0, start)
    if total.isFinite, total > 0 {
      if clipStart + length > total { clipStart = max(0, total - length) }
    }
    let clipLength = total.isFinite && total > 0
      ? min(length, total - clipStart)
      : length
    guard clipLength > 0.5 else {
      completion("audio too short")
      return
    }
    let startTime = CMTime(seconds: clipStart, preferredTimescale: 600)
    let range = CMTimeRange(
      start: startTime,
      duration: CMTime(seconds: clipLength, preferredTimescale: 600)
    )

    try? FileManager.default.removeItem(at: outURL)
    let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)

    let videoInput = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: image.width,
        AVVideoHeightKey: image.height,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: 2_000_000,
          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
      ]
    )
    videoInput.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: videoInput,
      sourcePixelBufferAttributes: nil
    )

    let audioInput = AVAssetWriterInput(
      mediaType: .audio,
      outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 2,
        AVSampleRateKey: 44_100,
        AVEncoderBitRateKey: 192_000,
      ]
    )
    audioInput.expectsMediaDataInRealTime = false

    guard writer.canAdd(videoInput), writer.canAdd(audioInput) else {
      completion("writer inputs")
      return
    }
    writer.add(videoInput)
    writer.add(audioInput)

    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = range
    let readerOutput = AVAssetReaderTrackOutput(
      track: audioTrack,
      outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM]
    )
    guard reader.canAdd(readerOutput) else {
      completion("reader output")
      return
    }
    reader.add(readerOutput)

    guard reader.startReading() else {
      completion("reader: \(reader.error?.localizedDescription ?? "start failed")")
      return
    }
    guard writer.startWriting() else {
      reader.cancelReading()
      completion("writer: \(writer.error?.localizedDescription ?? "start failed")")
      return
    }
    // Audio samples keep their source timestamps, so the session starts there.
    writer.startSession(atSourceTime: startTime)

    let state = WriterState(
      writer: writer,
      reader: reader,
      videoInput: videoInput,
      audioInput: audioInput,
      adaptor: adaptor,
      readerOutput: readerOutput,
      pixelBuffer: pixelBuffer,
      startTime: startTime,
      totalFrames: Int((clipLength * Double(fps)).rounded(.up)),
      outURL: outURL,
      completion: completion
    )
    let group = DispatchGroup()

    group.enter()
    videoInput.requestMediaDataWhenReady(on: DispatchQueue(label: "nazrin.story.video")) {
      state.pumpVideo(fps: fps, group: group)
    }
    group.enter()
    audioInput.requestMediaDataWhenReady(on: DispatchQueue(label: "nazrin.story.audio")) {
      state.pumpAudio(group: group)
    }
    group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
      state.finish()
    }
  }

  /// Each input is only touched from its own serial queue.
  private final class WriterState: @unchecked Sendable {
    let writer: AVAssetWriter
    let reader: AVAssetReader
    let videoInput: AVAssetWriterInput
    let audioInput: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let readerOutput: AVAssetReaderTrackOutput
    let pixelBuffer: CVPixelBuffer
    let startTime: CMTime
    let totalFrames: Int
    let outURL: URL
    let completion: (String?) -> Void
    private var frame = 0
    private var videoDone = false
    private var audioDone = false
    private var audioSamples = 0

    init(
      writer: AVAssetWriter,
      reader: AVAssetReader,
      videoInput: AVAssetWriterInput,
      audioInput: AVAssetWriterInput,
      adaptor: AVAssetWriterInputPixelBufferAdaptor,
      readerOutput: AVAssetReaderTrackOutput,
      pixelBuffer: CVPixelBuffer,
      startTime: CMTime,
      totalFrames: Int,
      outURL: URL,
      completion: @escaping (String?) -> Void
    ) {
      self.writer = writer
      self.reader = reader
      self.videoInput = videoInput
      self.audioInput = audioInput
      self.adaptor = adaptor
      self.readerOutput = readerOutput
      self.pixelBuffer = pixelBuffer
      self.startTime = startTime
      self.totalFrames = totalFrames
      self.outURL = outURL
      self.completion = completion
    }

    func pumpVideo(fps: Int32, group: DispatchGroup) {
      while videoInput.isReadyForMoreMediaData && !videoDone {
        let time = CMTimeAdd(startTime, CMTime(value: CMTimeValue(frame), timescale: fps))
        if frame >= totalFrames || !adaptor.append(pixelBuffer, withPresentationTime: time) {
          videoDone = true
          videoInput.markAsFinished()
          group.leave()
          return
        }
        frame += 1
      }
    }

    func pumpAudio(group: DispatchGroup) {
      while audioInput.isReadyForMoreMediaData && !audioDone {
        guard let sample = readerOutput.copyNextSampleBuffer(),
          audioInput.append(sample)
        else {
          audioDone = true
          audioInput.markAsFinished()
          group.leave()
          return
        }
        audioSamples += 1
      }
    }

    func finish() {
      let readerError = reader.status == .failed ? reader.error : nil
      reader.cancelReading()
      writer.finishWriting { [self] in
        if writer.status == .completed, audioSamples > 0 {
          completion(nil)
        } else {
          try? FileManager.default.removeItem(at: outURL)
          let reason =
            readerError?.localizedDescription
            ?? writer.error?.localizedDescription
            ?? (audioSamples == 0 ? "no audio samples" : "writer status \(writer.status.rawValue)")
          completion(reason)
        }
      }
    }
  }

  private static func pixelBuffer(from image: CGImage) -> CVPixelBuffer? {
    let width = image.width
    let height = image.height
    let attrs: [CFString: Any] = [
      kCVPixelBufferCGImageCompatibilityKey: true,
      kCVPixelBufferCGBitmapContextCompatibilityKey: true,
    ]
    var buffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      kCFAllocatorDefault,
      width,
      height,
      kCVPixelFormatType_32ARGB,
      attrs as CFDictionary,
      &buffer
    )
    guard status == kCVReturnSuccess, let buffer else { return nil }

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard
      let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
      )
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
