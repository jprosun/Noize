# noize-sound-algo — nâng độ thật cho âm thuật toán

Nhánh `wave4/noize-sound-algo`. Phạm vi: 16 âm còn tạo bằng thuật toán. Giữ nguyên id, variant, tham số có nhãn và ý nghĩa của chúng. Các variant đã chuyển sang bản thu giữ **đúng từng bit**: golden fingerprint 40 s của 73 âm ngoài phạm vi, chụp trước khi sửa, so lại sau mọi thay đổi, kết quả `changed: []`.

## Kiến trúc

- **Primitive mới, public, trong `NoizeDSP/Primitives/`.** API của các primitive sẵn có không đổi.
  - `BubbleBank`: bọt van den Doel. Tần số Minnaert f₀ = 3287/r(mm) Hz, tắt dần d = 0,043f + 0,0014f^1,5, cao độ trượt lên f(t) = f₀(1 + ξdt), bán kính phân bố luật lũy thừa. 8 làn SIMD, tự quay làn.
  - `ImpactBank`: va chạm, gồm tràng ồn qua cộng hưởng (cực phức) và click có dấu.
  - `ModalBody`: thân 8 mode (tấm tôn, tấm kính, mạn thuyền, thân toa).
  - `FlickerDrift`: trôi chậm kiểu 1/f.
  - `EarlyReflections`: 6 tia phản xạ sớm, xen trái/phải.
  - `FastMath`: hàm nội bộ.
- **Engine mới, nội bộ.** Engine gốc tạo `algo: AlgoDelegate?` chỉ cho variant trong phạm vi, nên variant giữ nguyên không bao giờ đi vào nhánh đó.
  - `FountainEngine` (water/fountain), `AfterRainEngine` (drips/after_rain), `LakeEngine` (waves/lake), `RainSurfaceEngine` (rain/tin_roof và window), `CicadaEngine` (insects/cicadas).
  - Dùng chung `AlgoKit`: đồng hồ sự kiện lượng tử theo tick 32 mẫu, ồn, lọc.
- **Viết lại tại chỗ** (mọi variant của engine đều trong phạm vi): `UnderwaterEngine`, `BabbleEngine`, `CityEngine`.
- **Sửa tại chỗ, chỉ nhánh của variant trong phạm vi:** `TrainEngine`, `FrogsEngine`, `BirdsEngine` (chỉ nhánh owl).
- **Thời gian thực.** Render không cấp phát, không khóa, không Array/String. Sự kiện đặt theo mẫu tuyệt đối nên kết quả không phụ thuộc kích thước khối (512 so với 333: sai khác < 1e-6).
- **CPU.** Phép mask SIMD generic của Swift (`replacing(with:where:)`, đổi kiểu từng phần tử) rất chậm, nên đã thay bằng:
  - pha số nguyên `&+=` tự quay vòng;
  - đổi bit sang số thực bằng mẹo gắn số mũ (`unsafeBitCast((x >> 9) | 0x3F800000)`).
  - Giọng người và xe chạy ở nửa tần số lấy mẫu rồi nội suy tuyến tính: chúng đều đã lọc dưới khoảng 6 kHz.

## Trước / sau từng âm

Số đo "sau": 62 s ở tham số catalog, seed 42, 48 kHz, Release. Mức là RMS toàn phần, riêng owl là RMS khi có tiếng. CPU là thời gian luồng để render 60 s. Số đo "trước" của nhóm 2–4 đo trên bản cũ ngay trước khi sửa. File nghe bản cũ nằm ở `build/auditions-algo/before/`.

### Nhóm 1: nước (bọt van den Doel)

| Âm | Trước | Sau | Số đo sau |
|---|---|---|---|
| fountain | Ồn lọc dải trong engine nước chung | Nền rì rào, tia nước, tóe (200–1100 lần/s), bọt nhỏ luật lũy thừa 0,3–3 mm, tiếng "tõm" to 0,6–3 lần/s kèm bọt 2–5 mm; phản xạ sớm 30 ms | −19,9 dB, trọng tâm 2843 Hz, LR 0,46, CPU 0,083 s |
| after_rain | Giọt rời rạc chung một kiểu | 8 nguồn nhỏ giọt cố định (vũng nước, lá, kim loại, đất, chậu), mỗi nguồn có nhịp và tiếng riêng; giọt lạc Poisson, giọt xa, bọt ở máng xối, mưa phùn mỏng; phòng thay đổi theo `space` | −20,3 dB, trọng tâm 2037 Hz, LR 0,65, CPU 0,067 s |
| rain_tin_roof | Cộng hưởng 6 mode kích bằng ồn | Mỗi hạt là xung lực ngắn đúng mẫu đập vào hai tấm tôn trái/phải (thân 8 mode, mode chính ở `resonanceHz`, Q 70); tiếng xì kim loại dày (3 allpass); tiếng thình của mái; giọt to từ cây gõ ngân; máng xối róc rách có bọt | −20,0 dB, trọng tâm 2351 Hz, đỉnh 2800 Hz ≥ 6 dB, CPU 0,097 s |
| rain_window | Tiếng gõ kính và dòng chảy dạng ồn | Mưa ngoài nghe qua kính (tối, `distance` đổi độ tối); hạt gõ "tách" kèm tiếng "bộp" của tấm kính; dòng nước chảy xuống là chuỗi tiếng tách li ti; hai chỗ nhỏ giọt ở bậu cửa gần đều, có bọt; phòng 12 ms | −20,2 dB, trọng tâm 1018 Hz, LR 0,04, CPU 0,061 s |
| underwater | Ồn nâu lọc | Ồn nâu trầm có tâm lọc trôi 1/f, lớp xa; chuỗi bọt lớn 3–9 mm (0,3 + 8b² chuỗi/phút), mỗi chuỗi 3–12 bọt cách 40–90 ms | −19,2 dB, trọng tâm 230 Hz, LR 0,02, CPU 0,051 s |
| aquarium | Ồn và ù | Ù máy bơm 50/100/150/200 Hz (pha theo seed) kèm rè nhẹ; rung tủ; nước lọc; bọt li ti 0,35–1,6 mm (200 + 400b lần/s); tiếng nổ ở mặt nước; giọt rơi từ bộ lọc; thỉnh thoảng bọt to | −20,1 dB, trọng tâm 1728 Hz, ù 50 Hz đạt 6–20 dB, CPU 0,082 s |
| lake_lapping | Sóng dạng ồn có bao hình | Mỗi con sóng: nước dâng "xào", cú vỗ "óc" vào mạn thuyền (thân 8 mode 92–940 Hz) kèm 1–3 cú vỗ phụ, nước rút róc rách qua sỏi (bọt 1,5–5 mm, tiếng tách thưa dần); nhịp lệch ±32%, cứ 3–6 con có một con lớn; nền hồ không bao giờ im | −19,6 dB, trọng tâm 1046 Hz, LR 0,06, CPU 0,083 s |

### Nhóm 2: giọng người

| Âm | Trước | Sau | Số đo trước → sau |
|---|---|---|---|
| cafe | Mọi giọng chung một nguồn ồn qua 4 dải formant, không có cao độ | Mỗi người một giọng: răng cưa ở f₀ riêng (nam 95–140 Hz, nữ 175–240 Hz), câu hạ giọng, âm tiết nhấn nhô lên, rung nhẹ; ba formant trượt giữa 10 nguyên âm Peterson–Barney; phụ âm đầu (tắc, xát, mũi); câu 3–12 âm tiết; nhường lượt theo cặp; ly tách và thìa khuấy giữ nguyên | −20,5 → −20,0 dB; LR 0,89 → 0,65; CPU 0,080 → 0,098 s |
| library | Ồn thì thầm qua dải | Thì thầm thật: chỉ có hơi đi qua formant từng người, có tiếng xì; lật trang giữ nguyên | −19,0 → −20,1 dB; trọng tâm 2464 → 3567 Hz; CPU 0,076 → 0,066 s |
| crowd | Như cafe, thêm nền | 8 giọng riêng ở xa cộng nền rì rầm hai dải trôi chậm (đã bỏ nhịp nổi 2–4 Hz) | −20,4 → −19,5 dB; LR 0,85 → 0,08; CPU 0,088 → 0,083 s |

### Nhóm 3: con vật

| Âm | Trước | Sau | Số đo trước → sau |
|---|---|---|---|
| frogs | Chuỗi xung qua 2 cộng hưởng, F1 trượt | Giữ mô hình; thêm nhịp xung chậm dần trong mỗi tiếng ộp (+10% → −10%, túi kêu xẹp dần) | Mức có cổng đạt; CPU 0,085 → 0,088 s |
| cicadas | Ồn dải × điều biên sin 120–380 Hz (rè trơn) | Chuỗi xung tymbal 150–450 xung/s (lệch ±2%) kích cộng hưởng bụng Q≈22 quanh `pitchHz`; nửa số con kêu theo cụm 12–30 Hz; mỗi đợt lên (nhịp nhanh dần, cao độ +5%), giữ, tắt (nhịp chậm dần), nghỉ | −21,9 → −20,0 dB; trọng tâm 7037 → 6916 Hz; CPU 0,056 → 0,046 s |
| owl | Tiếng hú cao độ đi xuống thẳng | Cao độ lên khoảng 3,5% rồi trượt xuống; tiếng cuối câu dài 0,6–1 s và rung "hoooo-o-o-o" (biên độ và cao độ rung khoảng 10 Hz), giống cú thật | Có tiếng −19,1 → −20,7 dB; vẫn im giữa các lần kêu (< −55 dBFS) |

### Nhóm 4: phố và tàu

| Âm | Trước | Sau | Số đo trước → sau |
|---|---|---|---|
| city_distant | Xe dùng chung 4 dải ồn, chỉ có pan và bao hình | Mỗi xe có quỹ đạo thật: khoảng cách tới đường 10–22 m, vận tốc riêng; mức ≈ 1/r; pan theo góc; Doppler làm tiếng lốp và nhịp nổ máy cao lên rồi trầm xuống ("vèooo"); xa thì tối; xe máy, ô tô, xe tải mỗi loại một kiểu | −19,3 → −20,0 dB; trọng tâm 192 → 532 Hz; CPU 0,078 → 0,067 s |
| highway | Như trên | Như trên, xe cách 35–70 m, 20–33 m/s (Doppler ±8%) | −19,8 → −20,1 dB; CPU 0,094 → 0,102 s |
| train | Cạch bằng bandpass cố định cộng sine 70 Hz | Cạch là va chạm ồn 280–650 Hz kèm "tách" kim loại ở giá gần; thân toa 8 mode (38–330 Hz) ngân "bùm"; khớp ray to nhỏ không đều, thỉnh thoảng một khớp xấu; toa trước/sau cạch nhỏ, đục hơn ở độ lệch cố định; tiếng lăn bánh có tâm dải 300–700 Hz theo tốc độ | −20,0 → −20,0 dB; CPU 0,069 → 0,077 s |

### Mục chung (nhóm 5)

- Trôi 1/f (`FlickerDrift`): fountain, after_rain, underwater, lake, tin_roof/window, crowd.
- Trái/phải tách hẳn: mỗi nguồn có pan riêng, ồn độc lập từng kênh.
- Phản xạ sớm: fountain, after_rain, aquarium, deep, lake, tin_roof/window, cicadas.
- Không lặp cứng: mọi nhịp đều lệch ngẫu nhiên.

## Kiểm thử

- **Test mới.** `AlgoPrimitiveTests` (9 test):
  - Minnaert và công thức tắt dần;
  - bọt kêu đúng cao độ và tắt đúng mô hình (±2 dB);
  - cao độ trượt lên;
  - phân bố luật lũy thừa;
  - va chạm kêu đúng tần số;
  - hai bank không phụ thuộc khối;
  - ModalBody;
  - FlickerDrift;
  - EarlyReflections.
- **Toàn gói ở Release** (14/12/2026): NoizeDSPTests 268 test / 41 suite xanh, gồm NatureEngineTests, LifeEngineTests và benchmark; hai target khác 120 và 58 test xanh. Số đo của các variant đã chuyển sang bản thu không đổi.
- **Một lỗi có sẵn, không liên quan:** `NoizeToolsTests/ToolsSupportTests.testPeakLimitedGainKeepsPeakUnderCeiling` đỏ. Test mong `peakLimitedGainDb(peak: 1.0) == -1`, nhưng 20·log10(0,89) = −1,01 làm tròn xuống bước 0,5 ra −1,5. Đây là code test của noize-qa (đợt 3), nhánh này không đụng tới.
- Không có cảnh báo biên dịch (đã `touch` mọi file sửa trước khi build).

## Ghi chú cho lead

- Không đổi file hợp đồng; không cần đề xuất trong `CONTRACT-CHANGES.md`.
- `ImpactBank.trigger(click:)` nhận −1…1. Dấu là chiều xung, đổi dấu ngẫu nhiên để các tiếng gõ không dồn thành DC. `ImpactBank` là primitive mới của đợt này.
- CPU cao nhất là cafe 0,098 s, highway 0,102 s và rain_tin_roof 0,097 s, đều dưới 0,15 s. Khi máy đang tải nặng thì số đo đồng hồ thường sẽ cao hơn.
- File nghe: `build/auditions-algo/<id>.wav` (30 s, bản mới); bản cũ của nhóm 2–4 ở `build/auditions-algo/before/`.
