// SPDX-License-Identifier: AGPL-3.0-only
// "Telefonda oyna" (#1922): PS5/PS4 oyun sesinin bu cihazda çalınması. libchiaki sesi Opus paketleri olarak verir
// (ChiakiAudioSink); paketler AVAudioConverter ile (Apple'ın Opus çözücüsü, kAudioFormatOpus) PCM'e çevrilip
// AVAudioEngine ile çalınır. Kapalıyken paketler hemen atılır (olağan durum: ses yalnız "Telefonda oyna"da çalınır).
// Gecikme sınırı: çalınmayı bekleyen ses ~120 ms'yi geçerse yeni paket atılır, ses görüntünün gerisinde kalmaz.
// Android'de aynı iş play-output.c'de (MediaCodec "audio/opus" + AAudio).

import AVFoundation
import Foundation

public final class OpusAudioPlayer: @unchecked Sendable {
    /// Çalınmayı bekleyen sesin üst sınırı (sn).
    static let maxQueuedSeconds = 0.12

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "couchsubs.opus-audio")
    private var enabled = false
    private var channels = 2
    private var rate = 48_000
    private var frameSize = 480
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private var outputFormat: AVAudioFormat?
    /// Çalınmayı bekleyen kare sayısı (`lock`).
    private var queued = 0
    /// Ses oturumunu iOS'ta çalarken kurar (uygulama verir; PiP ve Xbox sesiyle aynı ayar).
    public var prepareSession: () -> Void = {}

    public init() {}

    public var isEnabled: Bool { lock.withLock { enabled } }

    public func setEnabled(_ on: Bool) {
        lock.withLock { enabled = on }
        queue.async { [weak self] in
            guard let self else { return }
            if on { self.open() } else { self.close() }
        }
    }

    /// libchiaki'nin ses başlığı (kanal, örnekleme hızı, paket başına kare).
    public func header(channels: Int, rate: Int, frameSize: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            let changed = channels != self.channels || rate != self.rate || frameSize != self.frameSize
            self.channels = max(1, channels)
            self.rate = rate > 0 ? rate : 48_000
            self.frameSize = frameSize > 0 ? frameSize : 480
            if changed, self.engine != nil {
                self.close()
                if self.lock.withLock({ self.enabled }) { self.open() }
            }
        }
    }

    /// Bir Opus paketi (libchiaki'nin iş parçacığından; çalma kapalıyken hemen döner).
    public func packet(_ data: Data) {
        let (on, waiting) = lock.withLock { (enabled, queued) }
        guard on, !data.isEmpty else { return }
        guard Double(waiting) < Double(rate) * Self.maxQueuedSeconds else { return }
        queue.async { [weak self] in self?.play(data) }
    }

    private func open() {
        guard engine == nil else { return }
        prepareSession()
        var description = AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                                                      mBytesPerPacket: 0, mFramesPerPacket: UInt32(frameSize), mBytesPerFrame: 0,
                                                      mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        guard let input = AVAudioFormat(streamDescription: &description),
              let output = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: AVAudioChannelCount(channels)),
              let converter = AVAudioConverter(from: input, to: output) else {
            RemotePlayLog.write("Telefonda oyna: Opus ses çözücüsü açılamadı")
            return
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: output)
        do {
            try engine.start()
        } catch {
            RemotePlayLog.write("Telefonda oyna: ses birimi başlatılamadı (\(error.localizedDescription))")
            return
        }
        node.play()
        self.engine = engine
        self.node = node
        self.converter = converter
        inputFormat = input
        outputFormat = output
        lock.withLock { queued = 0 }
        RemotePlayLog.write("Telefonda oyna: oyun sesi bu cihazda çalınıyor (\(channels) kanal, \(rate) Hz)")
    }

    private func close() {
        guard let engine else { return }
        node?.stop()
        engine.stop()
        self.engine = nil
        node = nil
        converter = nil
        inputFormat = nil
        outputFormat = nil
        lock.withLock { queued = 0 }
    }

    private func play(_ data: Data) {
        guard let engine, let node, let converter, let inputFormat, let outputFormat else { return }
        // Kesintiden (arama, Siri) sonra birim durmuş olabilir: yeniden başlatılır.
        if !engine.isRunning {
            prepareSession()
            guard (try? engine.start()) != nil else { return }
            node.play()
        }
        let compressed = AVAudioCompressedBuffer(format: inputFormat, packetCapacity: 1, maximumPacketSize: max(data.count, 1500))
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            compressed.data.copyMemory(from: base, byteCount: data.count)
        }
        compressed.byteLength = UInt32(data.count)
        compressed.packetCount = 1
        compressed.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                              mDataByteSize: UInt32(data.count))
        // Opus paketi en çok 120 ms (48 kHz'de 5760 kare).
        guard let pcm = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(max(frameSize, 5760))) else { return }
        var given = false
        var error: NSError?
        _ = converter.convert(to: pcm, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return compressed
        }
        guard error == nil, pcm.frameLength > 0 else { return }
        let frames = Int(pcm.frameLength)
        lock.withLock { queued += frames }
        node.scheduleBuffer(pcm) { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.queued = max(0, self.queued - frames) }
        }
    }
}
