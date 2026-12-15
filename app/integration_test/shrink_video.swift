// 動画を小さくする（H.264、幅 588、約 1.1Mbps）。macOS 標準の AVFoundation だけで動く
//   swift integration_test/shrink_video.swift <入力.mov> <出力.mp4>
import AVFoundation

let args = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let out = URL(fileURLWithPath: args[2])
try? FileManager.default.removeItem(at: out)
let track = asset.tracks(withMediaType: .video)[0]
let size = track.naturalSize
let width = 588.0, height = (size.height * width / size.width / 2).rounded() * 2

let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output)
let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
  AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
  AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
  AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_100_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
])
writer.add(input)
writer.shouldOptimizeForNetworkUse = true
reader.startReading()
writer.startWriting()
writer.startSession(atSourceTime: .zero)
while let buf = output.copyNextSampleBuffer() {
  while !input.isReadyForMoreMediaData { usleep(1000) }
  input.append(buf)
}
input.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
if writer.status != .completed { print(writer.error!); exit(1) }
