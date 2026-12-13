# Noize · Bộ máy âm thanh

`NoizeAudioEngine` hiện thực `AudioEngineControlling`: nhận lệnh từ `AppModel` trên main actor, dựng và điều khiển `AVAudioEngine` trên hàng đợi điều khiển, còn âm được tính trong khối render của các `AVAudioSourceNode`. Mọi thứ liên quan tới thời gian (fade, hẹn giờ ngủ, chuông) chạy theo đồng hồ mẫu nên vẫn đúng khi khóa máy.

Chủ sở hữu: noize-engine (`Sources/NoizeAudio/Engine/`, `Tests/NoizeAudioTests/`). Mục 8 và 9 (SharedEngineState, LayerChain) là phần của noize-dsp (`Sources/NoizeDSP/Chain/`). Thuật toán primitive nằm ở `04-DSP-NEN-TANG.md`.

## 1. Thành phần

| Kiểu | File trong `Sources/NoizeAudio/Engine/` | Việc |
|---|---|---|
| `NoizeAudioEngine` | NoizeAudioEngine.swift | Mặt tiền `@MainActor`, giữ bản sao trạng thái cho main, phát sự kiện |
| `EngineCore` | EngineCore.swift | Sở hữu `AVAudioEngine`, mọi lời gọi AVFoundation, chạy trên `noize.engine.control` |
| `LayerRuntime` | LayerRuntime.swift | Một lớp đang sống: `layerID`, `soundID`, `generation`, generator, `LayerChain`, node, trạng thái (`active`, `retiring`) |
| `EQMapper` | EQMapper.swift | Đổi `EQSettings` thành 16 dải AVAudioUnitEQ, bù độ to, ramp khi đổi lớn |
| `BellScheduler`, `BellNodeRenderer` | Bells.swift | Lịch chuông, đẩy sự kiện vào `EventQueue`, khối render của BellNode |
| `PreviewPlayer` | PreviewPlayer.swift | Nghe thử 6 giây, giảm mix |
| `ImportedLibrary`, `FileLoopGenerator`, `FloatRingBuffer`, `Feeder` | Imported*.swift | Âm nhập: đăng ký, đọc file theo dòng, vòng lặp trộn chồng |
| `SpectrumTap` | SpectrumTap.swift | Tap phổ 64 dải |
| `AudioSessionController` | AudioSessionController.swift | AVAudioSession, thông báo hệ thống (`#if os(iOS)`) |
| `NowPlayingController` | NowPlayingController.swift | Màn hình khóa, lệnh từ xa (`#if os(iOS)`) |
| `EngineClock` | EngineClock.swift | Giờ treo tường tiêm vào được (`Date` thật hoặc giờ giả trong test) |
| `PerfStats` | PerfStats.swift | Đo thời gian render, chỉ bản Debug |
| `EngineError` | EngineError.swift | Lỗi ném ra |

`SharedEngineState`, `LayerChain`, `EventQueue`, `BellVoice` đến từ `NoizeDSP`.

## 2. Luồng và quyền sở hữu dữ liệu

| Luồng | Được làm | Không được làm |
|---|---|---|
| Main actor | Hàm công khai; bản đồ `layers: [UUID: LayerRuntime]`; gọi setter của `LayerChain`; `SharedEngineState.setMasterGain`; tạo generator và `LayerChain` (init được cấp phát, phải dưới 5 ms) | Gọi API của `AVAudioEngine` hay `AVAudioSession`; chờ hàng đợi điều khiển (`sync`) |
| Hàng đợi điều khiển `noize.engine.control` (serial, QoS userInitiated) | Mọi lời gọi `AVAudioEngine` (attach, connect, detach, start, pause, stop) và `AVAudioSession`; ghi lịch fade vào `SharedEngineState` (người ghi duy nhất); timer dọn dẹp 4 Hz; timer chuông 20 Hz khi có chuông chờ | Đụng vào UI; gọi `sync` về main |
| Luồng render | Khối render của LayerNode, BellNode, PreviewNode | Mọi điều cấm trong luật thời gian thực (06) |
| Hàng đợi `noize.engine.feeder` (serial, QoS utility) | Giải mã file âm nhập, nạp bộ đệm vòng | Đụng vào AVAudioEngine |
| Luồng tap | FFT phổ | Cấp phát lớn liên tục: dùng bộ đệm tạo sẵn |

- Main gửi việc sang hàng đợi điều khiển bằng `async`. Hàng đợi điều khiển báo về main bằng `Task { @MainActor in … }`.
- Sự kiện phát qua `AsyncStream<EngineEvent>` tạo với `bufferingPolicy: .bufferingNewest(32)`. `continuation.yield` an toàn từ mọi luồng.
- `isPlaying` là thuộc tính của main actor, chỉ đổi trên main.

## 3. Trạng thái engine

| Trạng thái | Ý nghĩa | `isPlaying` |
|---|---|---|
| `unprepared` | Chưa gọi `prepare` | false |
| `ready` | Đã dựng đồ thị, engine chưa chạy, session chưa kích hoạt | false |
| `starting` | Đang kích hoạt session và khởi động engine | true |
| `playing` | Engine chạy, mix đang phát | true |
| `pausing` | Đang nhỏ dần trước khi tạm dừng | false |
| `idleAlive` | Mix đã tắt nhưng engine vẫn chạy (phát im lặng) để chờ chuông, âm báo hoặc nghe thử | false |
| `paused` | `AVAudioEngine.pause()`, session còn kích hoạt | false |
| `stopped` | `AVAudioEngine.stop()`, session đã tắt | false |
| `interrupted` | Hệ thống đã dừng âm (cuộc gọi, Siri, báo thức) | false |
| `failed` | Khởi động thất bại sau khi đã thử lại | false |

Chuyển trạng thái:

| Từ | Tác nhân | Sang |
|---|---|---|
| `unprepared` | `prepare` thành công | `ready` |
| `ready`, `paused`, `stopped`, `idleAlive` | `play` | `starting` → `playing` (lỗi → `failed`) |
| `playing` | `pause(fadeOutSeconds:)` | `pausing` → `paused`, hoặc `idleAlive` nếu `keepAlive` |
| `playing` | hẹn giờ ngủ nhỏ dần xong | `stopped`, phát `.fadeOutCompleted` |
| bất kỳ, trừ `unprepared` | `stop()` | `stopped` |
| `playing`, `idleAlive`, `pausing` | interruption began | `interrupted` |
| `interrupted` | interruption ended, `shouldResume` và trước đó đang phát | `starting` → `playing` |
| `interrupted` | interruption ended không resume, hoặc app trở lại active mà chưa có ended | `paused` |
| bất kỳ | media services reset | dựng lại, về `ready`, rồi `play` nếu trước đó đang phát |
| `idleAlive` | hết lý do giữ sống (mục 11) | `paused` |
| `paused` | app vào nền mà không `keepAlive` | `stopped` |

`keepAlive` đúng khi có ít nhất một trong ba: còn chuông chờ trong `BellScheduler`; có âm báo phát trong 30 giây gần nhất; đang nghe thử.

## 4. Vòng đời

### `prepare(catalog:)`

1. Lưu catalog. Gọi lại lần hai chỉ cập nhật catalog.
2. `#if os(iOS)`: `AudioSessionController.configure(mixWithOthers:)` (mục 12). Đăng ký thông báo hệ thống (mục 13) và lệnh từ xa (mục 14).
3. Trên hàng đợi điều khiển: dựng đồ thị (mục 5), `engine.prepare()`. Không `start`.
4. Trạng thái `ready`. Lỗi ở bước 3 thì ném `EngineError.graphBuildFailed`.

### `apply(_ mix:)`

1. Lưu `mix.title` cho Now Playing.
2. So khác lớp (mục 6).
3. `setMasterVolume(mix.masterVolume)`, `setEQ(mix.eq)`. Hai lệnh này không làm gì nếu giá trị không đổi.
4. Gọi được ở mọi trạng thái trừ `unprepared`. Khi engine đang dừng, node vẫn được tạo và nối; âm chỉ chạy khi `play`.

### `play(fadeInSeconds:)`

1. Ném `EngineError.notPrepared` nếu chưa `prepare`. Đã `starting` hoặc `playing` thì không làm gì.
2. Main: `isPlaying = true`, trạng thái `starting`.
3. Hàng đợi điều khiển: `setActive(true)` (thử lại tối đa 3 lần, cách 1 giây); `engine.start()` nếu chưa chạy.
4. Lên lịch fade từ mức hiện tại (`currentFadeLevel`) tới 1 trong `fadeInSeconds`, bắt đầu ngay ở `currentSampleTime`.
5. Nếu có hẹn giờ ngủ đang chờ: cài lại theo giờ treo tường (mục 10).
6. Thành công: trạng thái `playing`, phát `.started`, cập nhật Now Playing. Thất bại: `isPlaying = false`, trạng thái `failed`, phát `.failed(<mô tả>)`.

### `pause(fadeOutSeconds:)`

1. Main: `isPlaying = false`, trạng thái `pausing`, phát `.paused` ngay.
2. Hàng đợi điều khiển: lên lịch fade từ `currentFadeLevel` về 0 trong `fadeOutSeconds` (tối thiểu 0,05 giây), ghi việc chờ `pendingFadeAction = .pause`.
3. Khi fade xong (mục 8): `keepAlive` thì sang `idleAlive`, ngược lại `engine.pause()` và sang `paused`.
4. `play` trong lúc `pausing`: hủy việc chờ, fade lên lại từ mức hiện tại, không có khoảng lặng.

### `stop()`

Hủy fade chờ, hủy chuông chờ, dừng nghe thử. Fade 0,1 giây, rồi `engine.stop()`, `setActive(false, options: .notifyOthersOnDeactivation)`. Giữ nguyên các `LayerRuntime` để lần `play` sau nhanh. Trạng thái `stopped`, phát `.stopped`.

## 5. Đồ thị và định dạng

```swift
let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate   // thường 48 000
let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!   // Float32, không xen kẽ

engine.attach(layerMixer)            // AVAudioMixerNode
engine.attach(masterEQ)              // AVAudioUnitEQ(numberOfBands: 16)
engine.attach(notchEQ)               // AVAudioUnitEQ(numberOfBands: 1), bypass ở Bản 1
engine.attach(limiter)               // AVAudioUnitEffect, Apple PeakLimiter
engine.attach(bellNode)              // AVAudioSourceNode

engine.connect(layerMixer, to: masterEQ, format: format)
engine.connect(masterEQ, to: notchEQ, format: format)
engine.connect(notchEQ, to: limiter, format: format)
engine.connect(limiter, to: engine.mainMixerNode, format: format)
engine.connect(bellNode, to: engine.mainMixerNode, format: format)
// LayerNode và PreviewNode nối vào layerMixer khi được tạo (mục 6, 15).
```

- `layerMixer.outputVolume = 1`, `engine.mainMixerNode.outputVolume = 1`. Âm lượng chỉ chỉnh trong `LayerChain` và `SharedEngineState`.
- Mọi node dùng chung `format`. Tần số lấy mẫu phần cứng đổi (mục 13) thì dựng lại toàn bộ với `format` mới.
- Bộ đệm của mọi chuỗi cấp phát sẵn 4096 khung. Nếu khối render dài hơn 4096 khung, chia thành các đoạn 4096.
- `SharedEngineState(sampleRate:)` tạo một lần cho mỗi đồ thị, mọi node dùng chung.

Khối render của một LayerNode:

```swift
let node = AVAudioSourceNode(format: format) { [unowned(unsafe) chain, unowned(unsafe) shared] _, timestamp, frameCount, bufferList in
    let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
    let left = buffers[0].mData!.assumingMemoryBound(to: Float.self)
    let right = buffers[1].mData!.assumingMemoryBound(to: Float.self)
    let stamp = timestamp.pointee
    let raw = stamp.mFlags.contains(.sampleTimeValid) ? stamp.mSampleTime : .nan
    let clock = shared.beginBlock(rawSampleTime: raw, frameCount: Int(frameCount))
    chain.render(left: left, right: right, frameCount: Int(frameCount), sampleTime: clock)
    return noErr
}
```

`runtime` giữ tham chiếu mạnh tới `chain` và `node` suốt đời node, nên `unowned(unsafe)` an toàn. Không bao giờ giải phóng `LayerChain` trước khi node đã detach.

## 6. Lớp âm: thêm, sửa, gỡ

### So khác trong `apply`

1. Lớp đang hoạt động (không phải `retiring`) khóa theo `LayerState.id`.
2. Với mỗi lớp mới (`id` chưa có): thêm.
3. Với mỗi lớp cũ không còn trong mix: gỡ.
4. Với lớp có cả hai bên: nếu `soundID` đổi thì gỡ lớp cũ rồi thêm lớp mới cùng `id`, tăng `generation`. Ngược lại chỉ cập nhật thông số (mục 7) và các `params` khác giá trị.
5. Không bao giờ để quá 8 lớp hoạt động. Lớp `retiring` (đang nhỏ dần để gỡ) không tính, nên tạm thời có thể tới 16 node gắn vào.

### Thêm lớp

1. Tìm âm: `catalog.sound(soundID)`; hoặc `ImportedLibrary` nếu `soundID` bắt đầu bằng `user:`. Không tìm thấy thì bỏ qua lớp và ghi log.
2. Seed: `fnv1a64(soundID) &+ UInt64(chỉ số lớp) &* 0x9E3779B97F4A7C15` (chỉ số lớp = vị trí trong `mix.layers`; công thức và giá trị kiểm tra trong 05-DU-LIEU.md).
3. Generator: `GeneratorFactory.make(EngineKind(rawValue: sound.engine)!, config: GeneratorConfig(sampleRate:, seed:, variant: sound.variant, params: catalog.resolvedParams(for: sound, overrides: layer.params) đổi sang Float))`. Âm nhập dùng `FileLoopGenerator` (mục 16).
4. `LayerChain(generator:, sampleRate:, maxFrames: 4096, calibrationGainDb: Float(sound.gainDb), shared:)`, rồi gọi các setter theo mục 7. Chuỗi tự hiện dần 1 giây từ khung render đầu tiên.
5. Main ghi `runtime` vào bản đồ. Hàng đợi điều khiển: `attach(node)`, `connect(node, to: layerMixer, format:)`.

### Gỡ lớp

1. Main: `chain.beginRemoval(fadeSeconds: 1)`, chuyển `runtime` sang danh sách `retiring`.
2. Timer dọn dẹp 4 Hz trên hàng đợi điều khiển: lớp nào `isFinishedRemoving` thì `disconnectNodeOutput(node)`, `detach(node)`, rồi báo main xóa `runtime` (giải phóng trên main, không bao giờ trên luồng render).
3. Lớp vẫn chưa xong sau 3 giây: detach luôn (phòng render không chạy vì engine dừng).
4. Engine đang dừng: gỡ ngay, không fade.

## 7. Ánh xạ thông số

### Lớp

| `LayerState` | Gọi | Công thức |
|---|---|---|
| `volume` 0…1 | `chain.setVolume` | `LayerChain` tự đổi sang biên độ: `gain = v²` |
| `pan` −1…1 | `chain.setPan` | luật cân bằng ở mục 9 |
| `muted` | `chain.setMuted` | làm mượt 20 ms |
| `lowCutHz` 20…2000 | `chain.setLowCut` | 20 = tắt |
| `highCutHz` 200…20 000 | `chain.setHighCut` | 20 000 = tắt |
| `animate` 0…1 | `chain.setAnimate` | mục 9 |
| `params[key]` | `chain.setParameter(key, Float(value))` | chỉ khóa có trong engine spec; generator tự làm mượt |

Bảng đường cong âm lượng `gain = v²` (dùng cho cả lớp và âm lượng tổng):

| Thanh trượt | 1,0 | 0,8 | 0,7 | 0,5 | 0,3 | 0,1 | 0 |
|---|---|---|---|---|---|---|---|
| dB | 0 | −3,9 | −6,2 | −12 | −20,9 | −40 | tắt |

### Âm lượng tổng và giới hạn an toàn

`masterGainFull = masterVolume² × maxVolume`. `shared.setMasterGain(masterGainFull)`, hoặc `masterGainFull × 0,316` (−10 dB) khi đang nghe thử. `setMaxVolume` và `setMasterVolume` đều tính lại. `maxVolume` mặc định 0,85 là trần tuyến tính, không đi qua đường cong.

Mức dự kiến ở bộ "Ngủ sâu" (Nâu 0,8; Mưa nhẹ 0,4; tổng 0,7; trần 0,85): khoảng −31 dBFS RMS trước limiter, khoảng −25 dBFS sau `preGain` +6 dB. 8 lớp ở mức tối đa sẽ chạm limiter; đó là chủ ý.

### `masterEQ` (16 dải)

| Dải | `filterType` | `frequency` | `bandwidth` | `gain` | `bypass` |
|---|---|---|---|---|---|
| 0, 1 | `.highPass` | `clamp(lowCutHz, 20, 1000)` | không dùng | 0 | `lowCutHz ≤ 20,5` |
| 2 | `.lowShelf` | 300 | 1,0 | `−4 × tilt` | `abs(tilt) < 0,01` |
| 3…12 | `.parametric` | `EQSettings.bandFrequencies[i − 3]` | 1,0 quãng tám | `clamp(bands[i − 3], −18, 6)` | `abs(gain) < 0,05` |
| 13 | `.highShelf` | 3000 | 1,0 | `+6 × tilt` | `abs(tilt) < 0,01` |
| 14, 15 | `.lowPass` | `clamp(highCutHz, 1000, min(20 000, 0,45 × sampleRate))` | không dùng | 0 | `highCutHz ≥ 19 950` |

- Hai dải highPass bậc 2 nối tiếp cho độ dốc 24 dB/quãng tám; tại tần số cắt giảm khoảng 6 dB (chấp nhận, ghi rõ trong giao diện là "cắt từ").
- Bù độ to tự động: `Δ = 10·log10(trung bình của 10^(g_i/10))` trên 10 dải parametric, trong đó `g_i` đã cộng −4 × tilt cho 31,5–250 Hz và +6 × tilt cho 4–16 kHz. `masterEQ.globalGain = −max(0, Δ)`, không thấp hơn −12 dB.
- Đổi nhỏ (kéo đồ thị, khoảng 60 lần/giây) gán thẳng. Đổi lớn (chọn preset, đặt lại, chênh hơn 3 dB hoặc hơn nửa quãng tám) thì ramp 120 ms trong 8 bước cách 15 ms: gain nội suy tuyến tính theo dB, tần số nội suy theo log.
- Bật một dải đang bypass: đặt về giá trị trung tính (gain 0 hoặc tần số biên), bỏ bypass, rồi ramp tới đích. Tắt: ramp về trung tính, rồi bypass.
- `notchEQ` dải 0: `.bandStop`, `frequency = notch.frequencyHz`, `bandwidth = notch.widthOctaves`, `bypass = !notch.enabled`. Bản 1 luôn bypass.

### Limiter

`AVAudioUnitEffect` với `componentType = kAudioUnitType_Effect`, `componentSubType = kAudioUnitSubType_PeakLimiter`, `componentManufacturer = kAudioUnitManufacturer_Apple`. Đặt bằng `AudioUnitSetParameter(limiter.audioUnit, id, kAudioUnitScope_Global, 0, value, 0)`:

| Tham số | Giá trị |
|---|---|
| `kLimiterParam_AttackTime` | 0,012 s |
| `kLimiterParam_DecayTime` | 0,06 s (mức tối đa, đỡ "bơm" với tiếng ồn) |
| `kLimiterParam_PreGain` | +6 dB |

## 8. SharedEngineState (noize-dsp)

Một đối tượng cho mỗi đồ thị. Giữ âm lượng tổng, một fade đang hiệu lực và đồng hồ mẫu liên tục. API công khai hiện có giữ nguyên; thêm ba thành phần ở mục 21.

### Dữ liệu

| Nhóm | Ai ghi | Ai đọc | Cách |
|---|---|---|---|
| `masterGain` | main | render | một `Double` căn lề, ghi đọc trực tiếp |
| Fade: `from`, `to`, `startSample`, `lengthSamples`, `active`, `fadeID` | hàng đợi điều khiển (người ghi duy nhất) | render | seqlock |
| `currentSampleTime`, `currentFadeLevel`, `completedFadeID`, `reachedZero`, `discontinuities` | render | hàng đợi điều khiển, main | mỗi giá trị một ô căn lề |
| Bản sao fade, `lastRawSampleTime`, `lastFrames`, `clockStart` | render | render | chỉ luồng render |

### Seqlock

Người ghi (hàng đợi điều khiển):

```
seq += 1            // lẻ: đang ghi
barrier()
ghi from, to, startSample, lengthSamples, active, fadeID
barrier()
seq += 1            // chẵn: xong
```

Người đọc, gọi một lần đầu mỗi khối trong `beginBlock`:

```
s1 = seq; barrier()
nếu s1 lẻ: giữ bản sao cũ
ngược lại: chép các trường vào bản sao tạm; barrier(); s2 = seq
           s2 == s1 thì nhận bản sao tạm, khác thì giữ bản sao cũ
```

Luồng render không bao giờ quay vòng chờ. Bản sao cũ trễ tối đa một khối, chấp nhận được. `barrier()` dùng cách ở 04 (mục EventQueue).

### Đồng hồ liên tục: `beginBlock(rawSampleTime:frameCount:) -> Double`

Mọi node gọi đầu khối. Mọi node của một đồ thị render tuần tự trên cùng một luồng, nên không có ghi tranh chấp.

1. `raw == lastRawSampleTime`: cùng chu kỳ với node trước, trả `clockStart`.
2. `raw == lastRawSampleTime + lastFrames`: chu kỳ mới bình thường, `clockStart += lastFrames`.
3. Còn lại (engine khởi động lại, `raw` là NaN, nhảy thời gian): `clockStart += lastFrames`, tăng `discontinuities`.
4. Lưu `lastRawSampleTime = raw`, `lastFrames = frameCount`. Ghi `currentSampleTime = clockStart + frameCount`.
5. Lần đầu (chưa có khối nào): `clockStart = 0`.

Đồng hồ này không lùi và không nhảy, nên fade đang chạy không giật khi engine khởi động lại. Lịch theo giờ treo tường được neo lại ở mục 10 và 11.

### Hệ số tại một mẫu: `gain(atSample:)`

Dùng bản sao fade của khối hiện tại:

```
nếu fade không active: fade = to
t = (sample − startSample) / lengthSamples
t ≤ 0: fade = from
t ≥ 1: fade = to; đánh dấu fadeID hoàn tất; nếu to == 0 thì reachedZero = 1
còn lại: s = 0,5 − 0,5·cos(π·t); fade = from + (to − from)·s
trả Float(fade × masterGain)
```

Đường cong cos nâng cho cả to dần và nhỏ dần: êm ở hai đầu; giữa fade giảm 6 dB; ở 80% thời gian còn −20 dB.

`currentFadeLevel` do render ghi ở cuối mỗi khối (giá trị fade, chưa nhân `masterGain`). Hàng đợi điều khiển dùng nó làm điểm xuất phát khi lên fade mới, nên đổi hướng giữa chừng không giật.

`consumeReachedZero()` (giữ nguyên API): hàng đợi điều khiển gọi 4 lần/giây; đọc xong xóa cờ.

### Lên lịch fade

Hàm `scheduleFade(from:to:startSample:lengthSamples:)` hiện có, gọi trên hàng đợi điều khiển:

- To dần khi `play`: `from = currentFadeLevel`, `to = 1`, `start = currentSampleTime`, `length = fadeIn × sampleRate`.
- Nhỏ dần khi `pause`: `from = currentFadeLevel`, `to = 0`, `start = currentSampleTime`.
- Hẹn giờ ngủ: mục 10.

## 9. LayerChain (noize-dsp)

Thứ tự xử lý mỗi khung, cho từng kênh:

```
x = generator (đã ghi vào bộ đệm trái, phải)
x = HP2(HP1(x))          // cắt trầm, bỏ qua khi tắt
x = LP2(LP1(x))          // cắt chói, bỏ qua khi tắt
x = x × gLớp[n]          // v², tắt tiếng, gỡ lớp, hiện dần, độ "sống", hiệu chỉnh
x = x × gPan(kênh)[n]
x = x × gTổng[n]         // nội suy tuyến tính trong khối từ SharedEngineState
```

### Bộ lọc riêng lớp

- Mỗi phía là Butterworth bậc 4 ghép từ hai `Biquad` cùng tần số, Q lần lượt 0,5412 và 1,3066 (giảm đúng 3 dB tại tần số cắt). Tổng 8 biquad mỗi lớp (2 kênh × 2 phía × 2).
- Tần số cắt làm mượt trong miền log với hằng số thời gian 30 ms. Hệ số biquad tính lại mỗi 32 khung khi tần số còn đang chạy, đếm theo chỉ số mẫu tuyệt đối.
- Bỏ qua cắt trầm khi cả đích và giá trị mượt ≤ 20,5 Hz. Bỏ qua cắt chói khi cả hai ≥ `min(19 900, 0,45 × sampleRate)`.
- Bật lại từ trạng thái bỏ qua: reset trạng thái biquad, đặt tần số ở biên, trộn chéo từ tín hiệu khô sang tín hiệu lọc trong 256 khung.

### Hệ số lớp `gLớp`

- `v²` của `setVolume`, nhân 0 khi `muted`; làm mượt một cực 20 ms (`Smoother`).
- Hiện dần: tăng tuyến tính 0 → 1 trong 1 giây kể từ khung render đầu tiên.
- Gỡ lớp: `beginRemoval(fadeSeconds:)` bật dốc tuyến tính 1 → 0 trong `fadeSeconds`; khi chạm 0, render ghi cờ để `isFinishedRemoving` trả true.
- Độ "sống": `RandomWalk(seed: seed lớp ^ 0xA5A5, minPeriodS: 8, maxPeriodS: 40)` cho `w` trong 0…1; `dB = (2w − 1) × 6 × animate`; tính mỗi 32 khung, nội suy tuyến tính giữa các điểm.
- Hiệu chỉnh: hằng số `10^(calibrationGainDb / 20)`.

### Pan

Luật cân bằng giữ 0 dB ở giữa:

```
(pl, pr) = Panner.gains(pan: p)        // cos, sin của (p + 1)·π/4
gL = min(1, pl × √2);  gR = min(1, pr × √2)
```

Ví dụ: `p = 0` cho 0 dB hai bên; `p = 0,5` cho trái −5,3 dB, phải 0 dB; `p = 1` tắt hẳn bên trái. Làm mượt 20 ms.

### Hệ số tổng `gTổng`

Mỗi khối tính `g0 = shared.gain(atSample: clock)` và `g1 = shared.gain(atSample: clock + frameCount)`, rồi nội suy tuyến tính trong khối. Âm lượng tổng đổi đột ngột cũng chỉ tạo một dốc dài một khối, không có tiếng tách.

### Tiết kiệm khi im

Nếu `g0`, `g1` và khối trước đều bằng 0, hoặc `gLớp` đã về 0 hơn 1 giây (lớp tắt tiếng hay âm lượng 0): không gọi generator, ghi 0 vào bộ đệm. Khi hệ số dương trở lại thì gọi generator tiếp, không `reset` (âm hiện dần nên không nghe thấy chỗ nối).

### Ngân sách

`LayerChain` dưới 0,08 ms cho mỗi khối 512 khung trên iPhone 11, chưa tính generator.

## 10. Hẹn giờ ngủ

`scheduleFadeOut(afterSeconds:durationSeconds:)`:

1. Main ghi lịch theo giờ treo tường: `fadeStartDate = now + afterSeconds`, `fadeEndDate = fadeStartDate + durationSeconds`, `pendingFadeAction = .sleepStop`. Gửi sang hàng đợi điều khiển.
2. Engine đang chạy: `startSample = currentSampleTime + (fadeStartDate − now) × sampleRate`, `lengthSamples = durationSeconds × sampleRate`, `from = currentFadeLevel`, `to = 0`.
3. Engine đang dừng: chỉ giữ lịch. Lần `play` sau cài lại theo bước 2. Nếu lúc đó đã vào khung fade (`now ≥ fadeStartDate`): cài fade bắt đầu ngay với `from` bằng giá trị đường cong tại `now`, kéo dài phần còn lại. Nếu đã quá `fadeEndDate`: bỏ lịch, không phát.
4. To dần của `play` và nhỏ dần của `pause` được ưu tiên vì `SharedEngineState` chỉ giữ một fade. Timer dọn dẹp thấy không có fade nào đang hiệu lực mà lịch ngủ chưa cài thì cài lại theo bước 2.
5. Fade ngủ xong (`consumeReachedZero()` và `pendingFadeAction == .sleepStop`): dừng như `stop()` nhưng không fade thêm, rồi phát `.fadeOutCompleted` thay cho `.stopped`. Nếu `keepAlive` (còn chuông chờ) thì sang `idleAlive` thay vì dừng hẳn.
6. Sau khi engine khởi động lại (interruption, đổi cấu hình, media reset), lịch được neo lại theo giờ treo tường ở bước 2.

`cancelScheduledFadeOut()`: xóa lịch; nếu fade ngủ đang chạy thì fade từ `currentFadeLevel` lên 1 trong 2 giây.

Sai số yêu cầu: bắt đầu và kết thúc fade lệch không quá một khối render so với giờ treo tường lúc lên lịch.

## 11. Chuông và âm báo

### Lịch chuông (hàng đợi điều khiển)

`scheduleBell(kind, strikes, afterSeconds)` thêm `strikes` mục vào danh sách sắp theo giờ treo tường:

| `BellKind` | Mã `a` | Khoảng cách giữa các tiếng | Cường độ tiếng 1, 2, 3, … |
|---|---|---|---|
| `singingBowl` | 0 | 6 giây | 1,0; 0,9; 0,8; giảm 0,1, tối thiểu 0,5 |
| `templeBell` | 1 | 8 giây | như trên |
| `gong` | 2 | 9 giây | như trên |
| `chime` | 3 | 2,5 giây | như trên |

- Timer 20 Hz (leeway 10 ms) chạy khi danh sách khác rỗng. Mục nào đến hạn trong 250 ms tới thì đẩy vào `EventQueue`: `AudioEvent(sampleTime: currentSampleTime + (due − now) × sampleRate, type: 1, a: mã, b: cường độ)`, rồi xóa khỏi danh sách.
- `cancelScheduledBells()`: xóa danh sách, đẩy `AudioEvent(type: 3)`.
- `playCue(cue)`: đẩy ngay `AudioEvent(sampleTime: 0, type: 2, a: mã cue, b: 1)`; mã cue: breatheIn 0, breatheOut 1, hold 2, tick 3. Ghi lại thời điểm để tính `keepAlive`.
- Có chuông chờ mà engine đang dừng: khởi động engine ở `idleAlive` (session kích hoạt, mix tắt) để app không bị treo khi khóa máy. Chuông cuối phát xong 12 giây mà không còn lý do giữ sống thì `engine.pause()`.

### Khối render của BellNode

1. `beginBlock` như mọi node.
2. Lấy hết sự kiện trong `EventQueue` bằng `pop()`, gộp vào mảng chờ cục bộ cấp phát sẵn 16 ô. Gặp `type 3` thì xóa mảng chờ.
3. Với mỗi sự kiện chờ có `sampleTime < clock + frameCount`: `type 1` gọi `voice.strike(kind: a, velocity: b)`; `type 2` gọi `voice.cue(a)`; rồi bỏ khỏi mảng.
4. Ghi 0 vào bộ đệm, `voice.render(addingTo:right:frameCount:)`, nhân `bellGain` (nội suy trong khối).
5. `voice.isSilent` và mảng chờ rỗng thì đặt `isSilence = true`.

Sai số: tiếng chuông bắt đầu ở đầu khối chứa thời điểm hẹn, tức lệch tối đa một khối.

`bellGain = min(maxVolume, max(0,15, 1,2 × masterVolume² × maxVolume))`: chuông nghe được kể cả khi mix rất nhỏ, không vượt giới hạn an toàn.

BellNode nhận voice qua giao thức nội bộ `BellVoicing` (strike, cue, render, isSilent). Mặc định bọc `BellVoice` của NoizeDSP; test tiêm voice phát xung để đo thời điểm chính xác.

## 12. AVAudioSession

- `prepare`: `setCategory(.playback, mode: .default, options: mixWithOthers ? [.mixWithOthers] : [])`. Không kích hoạt.
- `setMixWithOthers`: đặt lại category với options mới; nếu đang phát thì vẫn phát.
- `play` và lúc giữ sống: `setActive(true)` ngay trước `engine.start()`, trên hàng đợi điều khiển.
- `stop` và khi app vào nền lúc đang `paused`: `engine.stop()` rồi `setActive(false, options: .notifyOthersOnDeactivation)` để app khác phát tiếp.
- Category `.playback` vẫn kêu khi gạt nút im lặng và được phát nền nhờ `UIBackgroundModes = audio`.

### Kích thước khối I/O (`setPreferredIOBufferDuration`)

| Tình huống | Giá trị | Cách biết |
|---|---|---|
| App ở tiền cảnh, tab Tần số đang mở | 0,01 s | `setSpectrumEnabled(true)` (AppModel chỉ bật khi tab Tần số hoặc Nghe hiện) |
| App ở tiền cảnh, còn lại | 0,023 s | `didBecomeActive`, `setSpectrumEnabled(false)` |
| Màn hình tắt hoặc app ở nền | 0,05 s | `UIApplication.didEnterBackgroundNotification` (khóa máy khi app đang mở cũng gửi thông báo này) |
| Máy nóng (`ProcessInfo.thermalState` từ `.serious`) | 0,05 s và tắt phổ | `ProcessInfo.thermalStateDidChangeNotification` |

Giá trị thật do hệ thống chọn (thường 512, 1024 hoặc 2048 khung). Bộ đệm 4096 khung và việc chia đoạn ở mục 5 bảo đảm không vượt.

## 13. Gián đoạn và thay đổi đường ra

| Thông báo | Xử lý | Sự kiện |
|---|---|---|
| `interruptionNotification` began | Ghi `wasPlaying`, trạng thái `interrupted`, `isPlaying = false`. Hệ thống đã dừng engine | `.otherAudioTookOver` nếu lúc này `AVAudioSession.sharedInstance().isOtherAudioPlaying == true` (app khác phát nhạc); ngược lại `.interruptionBegan` |
| `interruptionNotification` ended có `.shouldResume` và `wasPlaying` | `setActive(true)`, `engine.start()`, neo lại lịch, to dần 1 giây | `.interruptionEnded(shouldResume: true)`, rồi `.started` |
| ended không có `.shouldResume` | trạng thái `paused` | `.interruptionEnded(shouldResume: false)` |
| app `didBecomeActive` mà vẫn `interrupted` | coi như ended không resume | `.interruptionEnded(shouldResume: false)` |
| `routeChangeNotification` lý do `.oldDeviceUnavailable` và route trước là tai nghe | `pause(fadeOutSeconds: 0,3)` | `.paused`, `.headphonesUnplugged` |
| `routeChangeNotification` lý do khác | cập nhật cờ `isHeadphoneRoute` | `.routeChanged(headphones:)` khi cờ đổi |
| `mediaServicesWereResetNotification` | Tạo `AVAudioEngine` mới, dựng lại đồ thị, tạo lại mọi `LayerRuntime` với cùng seed, đặt lại EQ, âm lượng, session; neo lại lịch; trước đó đang phát thì `play(fadeIn: 1)` | `.mediaServicesReset` |
| `AVAudioEngineConfigurationChange` | Đọc lại tần số lấy mẫu đầu ra. Đổi thì dựng lại mọi node và generator với tần số mới (seed giữ nguyên). Không đổi thì chỉ `engine.start()` lại nếu trước đó đang chạy. Neo lại lịch | `.started` nếu chạy lại |

Tai nghe: route hiện tại có ít nhất một đầu ra thuộc `.headphones`, `.bluetoothA2DP`, `.bluetoothLE`, `.bluetoothHFP`, `.usbAudio`. Loa ngoài là `.builtInSpeaker`. Engine giữ cờ `isHeadphoneRoute` (đã có trong hợp đồng) để AppModel cảnh báo khi phát binaural qua loa; mỗi khi cờ đổi thì gửi `.routeChanged(headphones:)`.

## 14. Màn hình khóa

### `MPNowPlayingInfoCenter.default().nowPlayingInfo`

| Khóa | Giá trị |
|---|---|
| `MPMediaItemPropertyTitle` | `mix.title` |
| `MPMediaItemPropertyArtist` | "Noize" |
| `MPMediaItemPropertyArtwork` | `MPMediaItemArtwork` từ ảnh `NowPlayingArtwork` trong `App/Assets.xcassets` (đã có) |
| `MPNowPlayingInfoPropertyPlaybackRate` | 1 khi `playing`, 0 khi khác |
| `MPMediaItemPropertyPlaybackDuration` | `totalSeconds` của lần gọi `setNowPlayingProgress` gần nhất; nếu chưa gọi mà có hẹn giờ ngủ: `fadeEndDate − thời điểm lên lịch` |
| `MPNowPlayingInfoPropertyElapsedPlaybackTime` | `elapsedSeconds` của `setNowPlayingProgress`; hoặc `now − thời điểm lên lịch` với hẹn giờ ngủ |
| `MPNowPlayingInfoPropertyIsLiveStream` | true khi `setNowPlayingProgress(nil, nil)` và không có hẹn giờ |

Cập nhật khi: play, pause, stop, đổi `mix.title`, lên hoặc hủy hẹn giờ ngủ, mỗi lần AppModel gọi `setNowPlayingProgress` (AppModel gọi khi phiên bắt đầu, đổi pha, tạm dừng, tiếp tục, kết thúc). Không cập nhật định kỳ (hệ thống tự tính thời gian trôi từ `playbackRate`).

### `MPRemoteCommandCenter`

- `playCommand`, `pauseCommand`, `togglePlayPauseCommand`: engine tự gọi `play(fadeInSeconds: 1)` hoặc `pause(fadeOutSeconds: 0,6)` của chính nó và phát `.started` hoặc `.paused`. AppModel phải xử lý hai sự kiện này theo kiểu "đồng bộ trạng thái", không coi là lỗi khi trùng với lệnh nó vừa gọi.
- `nextTrackCommand`, `previousTrackCommand`: tắt (`isEnabled = false`). Lead đã chốt không có chuyển bộ âm từ màn hình khóa (R-F14-3).
- Mọi lệnh khác tắt.

## 15. Nghe thử

- `preview(soundID:seconds:)` tạo một node tạm như một lớp: generator theo catalog với tham số mặc định, seed `fnv1a64(soundID) ^ 0xFFFF`. Không dùng `LayerChain`; node tự nhân `10^(gainDb/20) × bao hình × masterGainFull`.
- Bao hình: to dần 0,3 giây, giữ, nhỏ dần 1 giây kết thúc đúng `seconds` (mặc định 6).
- Trong lúc nghe thử: `shared.setMasterGain(masterGainFull × 0,316)` để mix giảm 10 dB (theo R-F02-7); hết nghe thử thì trả lại trong 0,5 giây.
- Nghe thử âm khác khi đang nghe: node cũ nhỏ dần 0,2 giây rồi gỡ, node mới bắt đầu.
- `stopPreview()`: nhỏ dần 0,3 giây.
- Engine đang dừng: khởi động ở `idleAlive` cho lần nghe thử; xong 0,5 giây mà không còn lý do giữ sống thì `engine.pause()`.
- Node tạm gỡ như lớp thường (mục 6).

## 16. Âm nhập

### Đăng ký

`registerImported(_:fileURL:)` trên main: mở `AVAudioFile(forReading:)` để kiểm. Lỗi thì ném:

| Lỗi | Khi |
|---|---|
| `EngineError.unsupportedAudioFile` | không mở được, không có kênh âm, hoặc định dạng không giải mã được |
| `EngineError.audioFileTooShort` | ngắn hơn 4 giây (cần đủ cho đoạn trộn chồng 2 giây) |
| `EngineError.audioFileTooLong` | dài hơn 60 phút |

Thành công thì lưu `(id, url, độ dài, định dạng)` vào `ImportedLibrary`. Gọi lại với cùng `id` thì thay. App mở lên gọi lại cho mọi âm đã nhập; file mất thì bỏ qua và ghi log.

### Đọc theo dòng thay vì nạp hết vào bộ nhớ

Nạp toàn bộ một file 20 phút dạng Float32 stereo tốn khoảng 460 MB, vượt giới hạn bộ nhớ của iPhone. Vì vậy `FileLoopGenerator` đọc dần:

- Mỗi generator có `FloatRingBuffer` stereo chứa 4 giây (khoảng 1,5 MB ở 48 kHz), một ghi một đọc, dùng cùng cách rào bộ nhớ như `EventQueue`.
- Hàng đợi `noize.engine.feeder` có timer 100 ms. Với mỗi generator đang sống, khi chỗ trống ≥ 0,5 giây thì đọc tiếp 0,5 giây bằng `AVAudioFile.read`, đổi sang định dạng engine bằng `AVAudioConverter` (file mono dùng `channelMap = [0, 0]`), rồi ghi vào vòng.
- `render` lấy đúng `frameCount` khung. Thiếu dữ liệu thì ghi 0 phần thiếu, tăng bộ đếm thiếu hụt.
- Generator tạo xong thì feeder nạp ngay 1 giây trước khi node được nối, để không có khoảng lặng đầu.

### Vòng lặp trộn chồng

Với độ dài `D` và đoạn trộn `X = 2 giây`, chuỗi phát là `[0, D − X)`, sau đó lặp mãi `{ chỗ nối, [X, D − X) }`. Chỗ nối dài `X`: `out = đuôi[D − X + i] × cos(θ) + đầu[i] × sin(θ)`, `θ = (π/2) × i / X`. Feeder đọc cả đuôi và đầu (hai lần `read` có đặt `framePosition`) để dựng chỗ nối.

### Độ to

Feeder đo `Loudness.kWeightedDb` trên 60 giây đầu khi đăng ký lần đầu, `gain = clamp(−20 − L, −12, +12)` dB, generator tự nhân (làm mượt 1 giây). Trước khi đo xong dùng −6 dB.

### Hủy đăng ký

`unregisterImported(id)`: lớp nào đang dùng âm đó thì gỡ có fade 0,3 giây; xóa khỏi thư viện. File trên đĩa do AppModel và noize-core xóa.

## 17. Tap phổ

- `setSpectrumEnabled(true)` khi engine đang chạy: `limiter.installTap(onBus: 0, bufferSize: 2048, format: nil)`. Engine khởi động sau đó thì gắn tap lúc khởi động. `false`: `removeTap(onBus: 0)`.
- Trong tap: trộn mono `(L + R)/2` vào bộ đệm 2048 tạo sẵn, `SpectrumAnalyzer.magnitudesDb`, `logBands(count: 64, minHz: 20, maxHz: 20 000, sampleRate:)`, kẹp −90…0 dB.
- Làm mượt mỗi dải: lên `old + 0,3 × (new − old)`, xuống `old + 0,1 × (new − old)`.
- Tối đa 30 lần/giây: bỏ qua khung đến sớm hơn 33 ms kể từ lần tính trước.
- Kết quả ghi vào mảng 64 phần tử bảo vệ bằng `OSAllocatedUnfairLock` (iOS 16 có). `currentSpectrum()` trả bản sao; chưa có dữ liệu thì trả 64 giá trị −90.

## 18. Hiệu năng và pin

| Mục | Ngân sách |
|---|---|
| Cả đồ thị, 8 lớp, iPhone 11, khối 512 khung ở 48 kHz (10,7 ms) | dưới 35% thời lượng khối (3,7 ms) |
| Một generator | dưới 0,3 ms mỗi khối 512 khung trên iPhone 11 |
| `LayerChain` | dưới 0,08 ms mỗi khối |
| Bộ nhớ engine (không tính âm nhập) | dưới 60 MB |

Đo:

- `PerfStats` (bản Debug): mỗi node đọc `mach_absolute_time()` đầu và cuối khối, ghi tổng, số khối, giá trị lớn nhất vào ô tạo sẵn. Hàng đợi điều khiển đọc mỗi 5 giây và ghi log `perf`.
- Trên máy thật: Instruments, mẫu Time Profiler, lọc luồng tên chứa `AURemoteIO` hoặc `IOThread`; mẫu Energy Log để xem pin khi khóa máy 30 phút.

Tiết kiệm pin:

- Khối I/O 0,05 s khi màn hình tắt (mục 12).
- Không tính phổ khi không bật; gỡ tap.
- Lớp im lặng không gọi generator (mục 9).
- Timer có leeway; timer chuông chỉ chạy khi có chuông chờ; feeder chỉ chạy khi có âm nhập đang sống.
- App vào nền lúc đang `paused` và không giữ sống thì dừng hẳn engine và tắt session.

## 19. Log và lỗi

`Logger(subsystem: "com.noize.app", category: …)` với các category `engine`, `session`, `graph`, `bells`, `imported`, `perf`. Tuyệt đối không log trong khối render: render chỉ tăng bộ đếm, hàng đợi điều khiển đọc rồi log.

`EngineError`: `notPrepared`, `graphBuildFailed`, `sessionActivationFailed(OSStatus)`, `engineStartFailed(OSStatus)`, `unsupportedAudioFile`, `audioFileTooShort`, `audioFileTooLong`.

| Tình huống | Phát hiện | Phục hồi | Sự kiện |
|---|---|---|---|
| `setCategory` lỗi | `prepare` | log; thử lại ở `play` | không |
| `setActive(true)` lỗi (đang có cuộc gọi, mã `insufficientPriority`) | `play` | thử lại 3 lần cách 1 giây | `.failed("Không mở được âm thanh vì máy đang bận")` |
| `engine.start()` lỗi | `play`, resume | dựng lại đồ thị một lần rồi thử lại | `.failed("Không khởi động được bộ máy âm thanh")` |
| Không tạo được generator (âm lạ, engine lạ) | `apply` | bỏ lớp, log | không |
| File âm nhập hỏng | `registerImported` | ném lỗi để AppModel báo người dùng | không |
| Thiếu dữ liệu âm nhập | render đếm | feeder tăng đoạn đọc lên 1 giây; log | không |
| Render quá 80% thời lượng khối | `PerfStats` | tắt phổ, log | không |
| Media services reset, đổi cấu hình | thông báo | mục 13 | mục 13 |

## 20. Kiểm thử (NoizeAudioTests)

### Chạy offline

- `NoizeAudioEngine` có hàm khởi tạo nội bộ cho test: `init(testMode: .offline(sampleRate: 48_000, blockSize: 512), clock: TestClock, generatorOverride: ((String) -> SoundGenerator)?, bellVoice: BellVoicing?)`.
- Chế độ offline: `engine.enableManualRenderingMode(.offline, format:, maximumFrameCount: 4096)` trước khi start; không có AVAudioSession, Now Playing (chạy được trên macOS).
- Hàm test `renderOffline(seconds:) -> (left: [Float], right: [Float])` render từng khối 512 bằng `renderOffline(_:to:)`, sau mỗi khối gọi `pumpControl(advance: blockDuration)`: tiến `TestClock`, chạy đồng bộ các việc của timer dọn dẹp, timer chuông, feeder. Không dùng timer thật trong test.
- Catalog test tối giản gồm hai âm giả; generator thay bằng `TestToneGenerator` (sin, tần số chọn được) và `TestNoiseGenerator` (ồn trắng đều, RMS −20 dBFS).

### Bộ test bắt buộc

| Test | Cách | Đạt khi |
|---|---|---|
| Chung đồng hồ | Hai lớp ghi lại `clock` mỗi khối | Hai dãy trùng nhau |
| To dần | `play(fadeInSeconds: 1)`, đo RMS từng khối trên tiếng ồn | Khối đầu ≤ −40 dB so với mức ổn định; đạt −0,5 dB của mức ổn định ở 1,0 s ± 1 khối |
| Hẹn giờ ngủ | `scheduleFadeOut(afterSeconds: 1, durationSeconds: 2)` | Trước 1 s − 1 khối không đổi quá 0,1 dB; sau 3 s + 1 khối ≤ −60 dB; `.fadeOutCompleted` trong 0,5 s sau khi hết fade |
| Thêm, bỏ lớp không tách | Âm sin 100 Hz biên độ 0,5; thêm lớp, bỏ lớp, đổi âm lượng từ 0,2 lên 1 | Bước nhảy giữa hai mẫu liền nhau luôn < 0,1 |
| Chuông đúng giờ | Voice xung tiêm vào; `scheduleBell(.singingBowl, strikes: 1, afterSeconds: 0,5)` | Xung xuất hiện ở 0,5 s ± 1 khối |
| Hủy chuông | Lên lịch rồi `cancelScheduledBells()` trước hạn | Không có xung |
| EQ cắt chói | Tiếng ồn trắng; so EQ phẳng với `highCutHz = 1000` | Năng lượng trên 4 kHz giảm ≥ 30 dB |
| Đường cong âm lượng | `masterVolume` 0,5 so với 1, `maxVolume = 1` | −12 ± 0,5 dB |
| Giới hạn an toàn | `maxVolume = 0,5` | Mức ra giảm 6 ± 0,5 dB |
| Limiter | 8 lớp ồn ở mức tối đa | Đỉnh ≤ 1,0 |
| Nghe thử giảm mix | Đang phát, gọi `preview` | Mix giảm 10 ± 0,5 dB trong lúc nghe thử, trở lại sau đó |
| Vòng lặp âm nhập | Tạo file WAV 10 s sin 100 Hz có pha cuối lệch pha đầu, đăng ký, phát qua chỗ nối | Bước nhảy giữa hai mẫu < 0,1; không thiếu dữ liệu |
| Xác định | Hai engine, cùng mix, cùng seed | Hai đầu ra giống hệt từng mẫu |
| Gỡ node | Bỏ một lớp, render 1,5 s | Số node gắn vào trở về như trước |
| Dựng lại khi đổi tần số | Giả lập đổi cấu hình sang 44 100 Hz | Lớp vẫn phát, seed giữ nguyên, không có NaN |

Kiểm trên máy thật (khóa máy, cuộc gọi, rút tai nghe, nút im lặng) nằm trong `08-KIEM-THU.md`.

## 21. Đề xuất sửa hợp đồng — đã chốt

| # | Đề xuất | Quyết định |
|---|---|---|
| 1 | `SharedEngineState.beginBlock`, `currentSampleTime`, `currentFadeLevel` | Nhận; stub đã có. Mọi node gọi `beginBlock` được (cùng `rawSampleTime` cho cùng kết quả) |
| 2 | Stub `BellVoice.swift` | Nhận; đã có trong `Engines/` |
| 3 | `EngineEvent.routeChanged(headphones:)`, `isHeadphoneRoute` | Nhận |
| 4 | `remoteNextScene`, `remotePreviousScene` | Không nhận; nút chuyển bài trên màn hình khóa tắt (R-F14-3) |
| 5 | `registerImported` trả về độ dài | Nhận: `@discardableResult ... throws -> TimeInterval` |
| 6 | Ảnh `NowPlayingArtwork` | Nhận; đã có trong `App/Assets.xcassets` (512 × 512) |
| 7 | Âm nhập đọc dần từ đĩa, 4 giây đến 60 phút | Nhận; 01 đã sửa R-F15-2, R-F15-3 theo |
| 8 | AppModel đồng bộ `.started`, `.paused` từ màn hình khóa | Nhận; ghi trong AppModel cho Đợt 3 |

Thêm từ 01: sự kiện `.otherAudioTookOver` (engine gửi thay `.interruptionBegan` khi lúc bắt đầu gián đoạn `AVAudioSession.sharedInstance().isOtherAudioPlaying == true`) và hàm `setNowPlayingProgress(elapsedSeconds:totalSeconds:)` cho thanh tiến độ màn hình khóa. Nghe thử hạ mix 10 dB.
