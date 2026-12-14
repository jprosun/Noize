# Nguồn bản thu

Đây là thư mục data âm duy nhất của Noize. 30 file mp3 lấy từ kho
https://github.com/graphoflife/meditation-sounds (thư mục `sounds/`, tải ngày 14/12/2026).
Kho đó cắt, cân mức, có file lọc bỏ tần thấp và mã hóa MP3 từ bản gốc trên Freesound.

Giấy phép: mọi bản thu là **CC0 1.0** (https://creativecommons.org/publicdomain/zero/1.0/).
Lead đã đối chiếu giấy phép trên trang Freesound gốc của rain-forest, ocean-gentle, river-babbling và
fire-crackling; các bản còn lại theo CREDITS.md của kho nguồn. CC0 không bắt buộc ghi tên, nhưng ghi để cảm ơn người thu.

| File | Bản gốc | Người thu |
| --- | --- | --- |
| rain-forest.mp3 | ForestRainShower1a.mp3 — https://freesound.org/people/AlanCat/sounds/383064/ | AlanCat |
| rain-heavy.mp3 | Rain_06.wav — https://freesound.org/people/Q.K./sounds/56311/ | Q.K. |
| rain-tent.mp3 | In the Tent - Rain — https://freesound.org/people/pulswelle/sounds/251233/ | pulswelle |
| storm-thunder.mp3 | Rain and thunder in Thailand — https://freesound.org/people/felix.blume/sounds/447510/ | felix.blume |
| storm-downpour.mp3 | Thunder and rain during the night in the Amazonian Rainforest — https://freesound.org/people/felix.blume/sounds/410078/ | felix.blume |
| thunder-1.mp3 … thunder-4.mp3 | Thunderstorm — https://freesound.org/people/regosss/sounds/238295/ | regosss |
| thunder-5.mp3, thunder-6.mp3 | Heavy Thunder Strike - no Rain - QUADRO.wav — https://freesound.org/people/BlueDelta/sounds/446753/ và Thunder Clap OWB KY 441x16.wav — https://freesound.org/people/Dave%20Welsh/sounds/194364/ (kho nguồn không ghi file nào là bản nào) | BlueDelta, Dave Welsh |
| wind-trees.mp3 | wind in the trees — https://freesound.org/people/deleted_user_229898/sounds/150174/ | tài khoản Freesound đã xóa |
| wind-howling.mp3 | Howling Wind Ambience — https://freesound.org/people/DBlover/sounds/405601/ | DBlover |
| ocean-waves.mp3 | Big waves hit land.wav — https://freesound.org/people/straget/sounds/412308/ | straget |
| ocean-gentle.mp3 | Beach Waves 04.wav — https://freesound.org/people/DylanTheFish/sounds/463250/ | DylanTheFish |
| river-babbling.mp3 | Murmuring Stream — https://freesound.org/people/borralbi/sounds/337614/ | borralbi |
| river-flowing.mp3 | River in Icelandic nature (ambience, 5 minutes) — https://freesound.org/people/askeseverin/sounds/376202/ | askeseverin |
| waterfall.mp3 | Þingvellir waterfall hard 2.wav — https://freesound.org/people/dikolson/sounds/130231/ | dikolson |
| cave-echo.mp3 | Water Dripping in Cave.wav — https://freesound.org/people/Sclolex/sounds/177958/ | Sclolex |
| cave-natural.mp3 | Drops in the small cave — https://freesound.org/people/Selector/sounds/402929/ | Selector |
| fire-crackling.mp3 | crackling_fire_021012.wav — https://freesound.org/people/moxobna/sounds/145774/ | moxobna |
| fire-forest.mp3 | campfire in a forest at night.wav — https://freesound.org/people/Duophonic/sounds/248303/ | Duophonic |
| chimes.mp3 | Wind chimes 1 — https://freesound.org/people/giddster/sounds/437337/ | giddster |
| bowl-1.mp3 | Tibetan singing bowl — https://freesound.org/people/enhuber/sounds/400819/ | enhuber |
| bowl-2.mp3 | singing bell hit 2.wav — https://freesound.org/people/ryancacophony/sounds/202017/ | ryancacophony |
| tanpura.mp3 | Tambura_Eb_fat.aiff — https://freesound.org/people/Kaczinski/sounds/506312/ | Kaczinski |

## Dùng cho âm nào

Số đo (`gainDb`, `trim`, `exclude`, `cuts`, `rootHz`) do `scripts/analyze-recordings.sh` tạo; cách dùng từng bản thu nằm ở mục `sounds` của `recordings.json` (xem `docs/progress/noize-sound-recorded.md`).

| File | Loại | Âm dùng |
| --- | --- | --- |
| bowl-1.mp3 | oneshot | singing_bowl (sự kiện) |
| bowl-2.mp3 | oneshot | singing_bowl (sự kiện) |
| cave-echo.mp3 | oneshot | cave_drips (sự kiện) |
| cave-natural.mp3 | oneshot | cave_drips (sự kiện) |
| chimes.mp3 | texture | wind_chimes (nền) |
| fire-crackling.mp3 | texture | campfire (nền), fireplace (nền) |
| fire-forest.mp3 | texture | campfire (nền), fireplace (nền) |
| ocean-gentle.mp3 | cycles | ocean_waves (nền), distant_surf (nền) |
| ocean-waves.mp3 | cycles | ocean_waves (nền), distant_surf (nền) |
| rain-forest.mp3 | texture | rain_light (nền), rain_leaves (nền), rain_heavy (nền) |
| rain-heavy.mp3 | texture | rain_light (nền), rain_leaves (nền), rain_heavy (nền) |
| rain-tent.mp3 | texture | rain_tent (nền) |
| river-babbling.mp3 | texture | stream (nền), waterfall (nền) |
| river-flowing.mp3 | texture | stream (nền) |
| storm-downpour.mp3 | texture | rain_heavy (nền) |
| storm-thunder.mp3 | texture | thunder_distant (nền) |
| tanpura.mp3 | texture | tanpura (nền) |
| thunder-1.mp3 | oneshot | thunder_distant (sự kiện) |
| thunder-2.mp3 | oneshot | thunder_distant (sự kiện) |
| thunder-3.mp3 | oneshot | thunder_distant (sự kiện) |
| thunder-4.mp3 | oneshot | thunder_distant (sự kiện) |
| thunder-5.mp3 | oneshot | thunder_distant (sự kiện) |
| thunder-6.mp3 | oneshot | thunder_distant (sự kiện) |
| waterfall.mp3 | texture | stream (nền), waterfall (nền) |
| wind-howling.mp3 | texture | wind_soft (nền), wind_forest (nền), wind_strong (nền), wind_mountain (nền) |
| wind-trees.mp3 | texture | wind_soft (nền), wind_forest (nền), wind_strong (nền), wind_mountain (nền) |

Muốn thêm bản thu: chỉ nhận CC0 (hoặc CC-BY và ghi tên ở đây), đặt file vào thư mục này, thêm dòng vào bảng và vào `recordings.json`.

## Bản thu nhóm NIGHT (đợt 5, "Đêm và sinh vật")

Hai mươi file `night-*.mp3` thay bốn file cũ của dế và chim (`crickets-close`, `crickets-night`, `birds-dawn`, `birds-forest`: bản lọc bỏ tần thấp, một con dế đơn không nền) và thêm bản thu cho ve sầu, ếch nhái, cú, mèo gừ gừ. Bản gốc là bản nghe thử chất lượng cao của Freesound (`cdn.freesound.org/previews/.../*-hq.mp3`). Mỗi file là một đoạn cắt từ bản gốc (có loại bỏ chỗ có chuông nhà thờ, khỉ, va chạm), lọc nhẹ tần thấp để bỏ tiếng ù gió, rồi mã hóa lại MP3 64–96 kbps cho vừa ngân sách dung lượng. Giấy phép: mọi bản gốc là **CC0 1.0** (https://creativecommons.org/publicdomain/zero/1.0/), đã đối chiếu dòng giấy phép trên trang từng âm ngày 14/12/2026.

| File | Bản gốc | Người thu | Đoạn dùng | Âm dùng |
| --- | --- | --- | --- | --- |
| night-crickets-tree.mp3 | 120724 Night tree crickets, summer, urban residential, Toronto.wav — https://freesound.org/people/TRP/sounds/616609/ | TRP | 0,4–72,5 s | crickets, night_insects (nền) |
| night-crickets-field.mp3 | Crickets At Night - Raw sound — https://freesound.org/people/Defelozedd94/sounds/522299/ | Defelozedd94 | 3–26, 30–38, 42–100 s | crickets, night_insects (nền) |
| night-insects-jungle.mp3 | Jungle nighttime 2 — https://freesound.org/people/SarahAGGross/sounds/737478/ | SarahAGGross | 3–105 s | night_insects (nền) |
| night-insects-mulu.mp3 | Insect Buildup Forest — https://freesound.org/people/absent1010/sounds/615011/ | absent1010 | 2–100 s | night_insects (nền) |
| night-cicadas-orchestra.mp3 | Cicada's orchestra — https://freesound.org/people/Jedo/sounds/396810/ | Jedo | 45–135 s | cicadas (nền) |
| night-cicadas-pulse.mp3 | Cicadas — https://freesound.org/people/dethrok/sounds/272169/ | dethrok | 2–45 s | cicadas (nền) |
| night-frogs-marsh.mp3 | Frogs at night — https://freesound.org/people/spiritvegetable/sounds/391437/ | spiritvegetable | 4–70 s | frogs (nền) |
| night-frogs-paddy.mp3 | ambience ricefield at night — https://freesound.org/people/rakun_id123/sounds/770270/ | rakun_id123 | 1,5–58,9 s | frogs (nền) |
| night-birds-bed-woods.mp3 | forest-birds3a.WAV — https://freesound.org/people/pborel/sounds/474342/ | pborel | 0–91 s đã **cắt bỏ mọi tiếng kêu nổi bật** (còn 31 s nền rừng dịu) | birds_morning, birds_forest (nền) |
| night-birds-calls-woods.mp3 | forest-birds3a.WAV — https://freesound.org/people/pborel/sounds/474342/ | pborel | 14 tiếng chim kêu cắt rời từ chính bản trên | birds_forest, birds_morning (sự kiện) |
| night-birds-bed-spring.mp3 | Spring Forest Birds [surround] — https://freesound.org/people/unfa/sounds/188838/ | unfa | 5–105 s đã cắt bỏ tiếng kêu nổi bật (còn 56 s nền) | birds_forest, birds_morning (nền) |
| night-birds-calls-spring.mp3 | Spring Forest Birds [surround] — https://freesound.org/people/unfa/sounds/188838/ | unfa | 12 tiếng chim kêu cắt rời từ chính bản trên | birds_forest (sự kiện) |
| night-birds-calls-dawn.mp3 | Dawn chorus.wav — https://freesound.org/people/Synge101/sounds/611453/ | Synge101 | 19 cụm chim hót nổi bật nhất | birds_morning (sự kiện) |
| night-birds-calls-morning.mp3 | Birds in the morning — https://freesound.org/people/myrinvp/sounds/472708/ | myrinvp | 20 cụm chim hót | birds_morning (sự kiện) |
| night-frogs-calls.mp3 | Wetlands Night - Frogs, toads, bird whistles — https://freesound.org/people/RealSquink/sounds/826445/ | RealSquink | 28 tiếng ếch kêu cắt rời | frogs (sự kiện) |
| night-owl-calm.mp3 | TAWNY OWL in calm Environment-natural reverb_4-Channel_44kHz.wav — https://freesound.org/people/BlueDelta/sounds/367964/ | BlueDelta | 10 tiếng kêu (loại chuông nhà thờ 37–49 s) | owl (sự kiện) |
| night-owl-tawny.mp3 | Tawny owl.wav — https://freesound.org/people/Elanor1995/sounds/688869/ | Elanor1995 | 4 tiếng kêu | owl (sự kiện) |
| night-owl-castle.mp3 | Tawny owl hooting — https://freesound.org/people/Patrick_Corra/sounds/745208/ | Patrick_Corra | 6 đoạn, 7 tiếng kêu | owl (sự kiện) |
| night-cat-purr.mp3 | Purring Cat — https://freesound.org/people/gecop/sounds/522115/ | gecop | 220–320 s | cat_purr (nền) |
| night-owl-air.mp3 | Crickets At Night - Raw sound — https://freesound.org/people/Defelozedd94/sounds/522299/ | Defelozedd94 | 42–82 s, mono, hạ rất nhỏ (−57 dBFS) làm không khí đêm dưới tiếng cú | owl (nền) |
