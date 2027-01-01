# TikKit — Tool TikTok & Media cá nhân cho iOS (Link sạch, GIF/APNG, Sticker AI & Kho Meme)

Ứng dụng iOS native (SwiftUI, `@Observable`, iOS 17+) dùng cá nhân — thuần Apple frameworks (không dùng thư viện bên thứ ba), tích hợp **Share Extension** nhận trực tiếp Link/Video/Ảnh, hỗ trợ **Apple Shortcuts (App Intents)**, tự động chạy **Unit Tests**, đóng gói `.ipa` qua **GitHub Actions (macOS)** và **tự cập nhật 1 chạm trong SideStore / AltStore**.

---

## Cài đặt & Cập nhật 1 chạm qua SideStore / AltStore (Khuyên dùng)

Chỉ cần thêm nguồn (Source) **1 lần duy nhất**, sau này mỗi khi có bản build mới chỉ cần mở SideStore trên iPhone bấm **Update** như App Store:

- **Link Source URL (Copy dán vào SideStore → Sources → `+`):**
  ```
  https://raw.githubusercontent.com/onlyflan/TikKit/sidestore-source/apps.json
  ```
- **Mở trên iPhone để thêm nhanh:**
  - SideStore: `sidestore://source?url=https://raw.githubusercontent.com/onlyflan/TikKit/sidestore-source/apps.json`
  - AltStore Classic: `altstore://source?url=https://raw.githubusercontent.com/onlyflan/TikKit/sidestore-source/apps.json`

### Các bước cài lần đầu bằng SideStore
1. Cài **SideStore** lên iPhone 1 lần duy nhất (theo hướng dẫn tại `sidestore.io`).
2. Mở **SideStore** → tab **Sources** → bấm **`+`** → dán link `apps.json` ở trên → **Add Source**.
3. Chọn **TikKit** → bấm **FREE / Install** → **nhớ chọn "Keep App Extensions"** để hiện nút **TikKit** trong menu *Chia sẻ* của TikTok / Photos / Safari.
4. Vào **Cài đặt iPhone → Cài đặt chung → Quản lý VPN & Thiết bị** → Tin cậy tài khoản Apple ID của bạn.

> **Tối ưu cho tài khoản Apple miễn phí:** Giữ đúng **2 App IDs** (`com.personal.tikkit.app` + `com.personal.tikkit.app.share`), không cần App Group hay entitlement đặc biệt — vừa gọn giới hạn 3 App IDs khi sideload. (`TikKitTests` chỉ chạy trên CI Simulator, không nhúng vào `.ipa`).

---

## Tính năng chính (v1.4.0 — 5 Tab + Shortcuts)

### 1. Link & Tải (Tab 1)
- **Lọc link sạch đa nền tảng:** Hỗ trợ TikTok / Douyin (tự phân giải link rút gọn `vt.`, `vm.`, `/t/`), **Instagram**, **YouTube / Shorts**, **X (Twitter)**, **Threads**, **Facebook** và các link web thông thường (bỏ `utm_*`, `fbclid`, `igsh`, `si`, `s`, `t`… nhưng giữ lại tham số cần thiết như `v`, `t`, `list` trên YouTube).
- **Tải video mượt có `%` tiến độ & nút Huỷ:** Hỗ trợ retry tự động khi TikWM bị giới hạn tốc độ tạm thời và fallback tự động từ Cobalt về TikWM.
- **Xoay / Lật & Chỉnh sửa Video MP4:** Xoay nhanh `90° / 180° / 270°`, lật ngang/dọc, cắt đoạn trên Filmstrip, chỉnh tốc độ (`0.5x – 2x`), tắt âm thanh (Mute) và áp bộ lọc màu (`Sống động`, `Trắng đen`, `Ấm áp`, `Retro`, `Meme Cháy`) rồi lưu thẳng về Ảnh hoặc nạp tiếp sang Studio.
- **Cobalt v10+ (Tuỳ chọn trong Cài đặt):** Nhập URL Cobalt tự host (hỗ trợ cả HTTP mạng LAN qua `NSAllowsLocalNetworking`) và **API Key lưu an toàn trong Keychain** để tải chất lượng HD 1080p từ Instagram, YouTube Shorts, X, Threads, Facebook.
- **Smart Clipboard:** Mở app sau khi copy link sẽ hiện banner 1 chạm xử lý (tự chặn báo giả khi bạn copy trong chính app).
- **TikTok Slide ảnh (`/photo/`):** Lưới ảnh gốc không watermark, **Lightbox** phóng to toàn màn hình (pinch-to-zoom, **xoay 90° / lật ngang**, copy/lưu/đưa sang Sticker AI), lưu hàng loạt, tải nhạc MP3 và **ghép Slide thành Video MP4 (720×1280, nền mờ nghệ thuật, kèm nhạc nền tự nhỏ dần cuối) hoặc GIF động**.
- **Âm thanh & Nhạc chuông:** Tải MP3 gốc hoặc tách `.m4a` offline; **Cắt đoạn với sóng âm (Waveform)** trực quan, kéo chọn vùng cắt & **Fade-in / Fade-out** (`0.5s`, `1s`, `2s`) xuất `.m4a` gửi sang GarageBand làm nhạc chuông iPhone.
- **Tách lời thoại AI (Speech-to-Text):** Chuyển tiếng nói Tiếng Việt / English thành văn bản (ưu tiên on-device nếu máy hỗ trợ).

### 2. Tạo GIF & APNG (Tab 2)
- **Filmstrip Timeline:** Dải ảnh thumbnail trực quan để kéo chọn `[bắt đầu, kết thúc]` cực nhanh + nút **Xem lặp** đúng đoạn đã chọn.
- **Xoay, Lật & Bộ lọc màu:** Xoay `-90° / +90°`, lật ngang/dọc xem trước trực tiếp (nút điều khiển & chữ meme vẫn đứng thẳng), kèm 6 bộ lọc màu CoreImage (`Gốc`, `Sống động`, `Trắng đen`, `Ấm áp`, `Retro`, `Meme Cháy`).
- **Hiệu ứng phát:** Hỗ trợ **Bình thường**, **Tua ngược (Reverse)** (streaming không tốn RAM) và **Boomerang (lặp đi-lùi)**.
- **Định dạng GIF hoặc APNG Siêu nét:** APNG giữ kênh alpha 8-bit siêu mượt cho Sticker động tách nền không bị răng cưa.
- **Tối ưu RAM & tốc độ:** Xuất nền (`Task.detached`), **streaming** ghi từng frame trực tiếp, **nút Huỷ tức thì**, và **giới hạn dung lượng tự động** (`< 5 MB`, `< 8 MB`).
- **Tỉ lệ cắt (Crop) & Chữ meme nâng cao:** Chọn `Gốc`, `1:1`, `4:3`, `3:4`, `16:9`, `9:16`; hỗ trợ **Chữ Trên & Dưới cổ điển**, chế độ **IN HOA**, **nền chữ (Nền tối / Nền sáng)**, đổi màu/cỡ chữ, viền tương phản và kéo trực tiếp vị trí chữ trên màn hình preview.

### 3. Sticker AI & Chụp ảnh HD (Tab 3)
- **Filmstrip Scrubber + `-1 frame / +1 frame`:** Chọn đúng khoảnh khắc biểu cảm từ video, hoặc chọn ảnh từ Thư viện / Slide / Share Extension.
- **Xoay, Lật, Nghiêng góc & Bộ lọc màu:** Xoay `90°`, lật ngang/dọc (áp dụng cho cả Vision AI, Sticker PNG & ảnh chụp HD), trượt **nghiêng góc (`-30°..+30°`)** không cắt góc và bộ lọc màu trực tiếp.
- **Chọn từng chủ thể (Vision AI iOS 17+):** Khi khung hình có nhiều người/vật, app tự đánh dấu khung và cho **chạm trực tiếp lên chủ thể** (hoặc bấm chip `Tất cả`, `Chủ thể #1`, `#2`…) để chỉ giữ nhân vật bạn muốn.
- **Tách nền on-device, viền màu, đổ bóng, Crop (`Gốc`, `1:1`, `4:3`, `3:4`, `16:9`, `9:16`) & Chữ meme kéo thả**, xuất **512×512 PNG trong suốt**; kèm nút **Chụp ảnh gốc HD** không nén về Photos.

### 4. Kho Meme Pro (Tab 4)
- **Cuộn mượt & tiết kiệm RAM:** Thumbnail được downsample và cache bất đồng bộ (`NSCache`), GIF preview được cache theo SHA256 và giải mã nền.
- **Xem lớn & Xoay/Lật nhanh:** Chạm vào bất kỳ GIF, Sticker hay Ảnh HD nào trong Kho để xem toàn khung, xoay 90°/lật ngang trực tiếp rồi Copy, Chia sẻ, Lưu Ảnh hoặc mở lại trong Sticker AI.
- **Tổ chức thông minh:** Đánh dấu **Yêu thích ★**, **Đổi tên**, **Gắn thẻ (Tags)** tuỳ chỉnh, lọc theo loại/yêu thích/thẻ và tìm kiếm tức thì.
- **Sao lưu & Khôi phục `.zip` (Quan trọng cho SideStore):** Nén toàn bộ `TikKitVault` ra 1 file `.zip` (thuần Swift + Apple `Compression` framework, có kiểm tra CRC32 & chống Zip-Slip) để cất lên iCloud Drive / Tệp; khôi phục chế độ **Gộp thêm** hoặc **Thay thế** bất cứ lúc nào.

### 5. Lịch sử & Cài đặt (Tab 5)
- Lịch sử link sạch kèm **nhãn nền tảng**, số tham số đã xoá và thanh **tìm kiếm**.
- Quản lý Smart Clipboard, chất lượng HD, Cobalt v10 endpoint + API Key (Keychain), fallback TikWM, Sao lưu/Khôi phục Kho Meme và dọn cache an toàn.

---

## Share Extension & Apple Shortcuts (Action Button / Back Tap)

- **Share Extension (`TikKit`):** Chạy trực tiếp từ menu *Chia sẻ* cho **Link**, **Text chứa link**, **Video** và **Ảnh** (chọn chia sẻ 1 ảnh từ Photos/Safari → **Tách nền Sticker AI trong TikKit**).
- **Apple Shortcuts (App Intents):** Mở app **Phím tắt (Shortcuts)** → tìm **TikKit** để gán vào **Action Button** hoặc **Chạm mặt lưng (Back Tap)**:
  1. **Làm sạch link TikTok** *(chạy nền, không cần mở app)*: Tự lấy link trong Clipboard → xoá tracking → copy lại link sạch.
  2. **Dán nhanh & Xử lý Clipboard**: Mở TikKit và tự bắt đầu xử lý link vừa copy.
  3. **Mở & Tải link bằng TikKit**: Nhận link từ một phím tắt khác và nạp thẳng vào app.

---

## Tự động kiểm thử & Build IPA (GitHub Actions)

Mỗi khi push lên GitHub, workflow `.github/workflows/build-ipa.yml` chạy **1 job duy nhất** (`build-and-test` trên `macos-15`):
1. Sinh project bằng **XcodeGen** (`project.yml`).
2. Chạy toàn bộ **`TikKitTests`** trên iOS Simulator (Link cleaner đa nền tảng, parser TikWM & Cobalt v10, `HistoryStore`, `VaultStore`, Crop/Subject hit-test/Fade clamping, `SimpleZipArchive` STORE/DEFLATE/CRC32/Zip-Slip).
3. Build unsigned **`TikKit.app`** (Release `iphoneos`) và kiểm tra **`TikKitShare.appex`** đã được nhúng.
4. Trên nhánh `main`, tự đóng gói `.ipa`, phát hành **GitHub Release** và cập nhật `apps.json` trên nhánh `sidestore-source` từ `metadata/sidestore-description.txt`.

## Cách cài thủ công qua Sideloadly (Windows)

Nếu không dùng SideStore, bạn vẫn có thể tải file `.ipa` mới nhất tại mục [Releases](https://github.com/onlyflan/TikKit/releases) rồi kéo thả vào [Sideloadly](https://sideloadly.io/) để cài.
