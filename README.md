# TikKit — Tool TikTok cá nhân cho iOS (Link sạch, GIF, Sticker AI & Kho Meme)

Ứng dụng iOS native (SwiftUI, iOS 17+) dùng cá nhân — tích hợp **Share Extension** chạy trực tiếp từ nút *Chia sẻ* trong app TikTok, tự động đóng gói file `.ipa` qua **GitHub Actions (macOS)** và hỗ trợ **tự cập nhật 1 chạm ngay trong SideStore / AltStore** mà không cần máy Mac hay cắm lại máy tính.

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
3. Chọn **TikKit** → bấm **FREE / Install** → **nhớ chọn "Keep App Extensions"** để hiện nút **TikKit** trong menu *Chia sẻ* của app TikTok!
4. Vào **Cài đặt iPhone → Cài đặt chung → Quản lý VPN & Thiết bị** → Tin cậy tài khoản Apple ID của bạn.

---

## Tính năng chính (v1.2.0 — 5 Tab)

1. **Link & Tải (Tab 1)**
   - **Smart Clipboard:** Mở app sau khi copy link TikTok sẽ tự hiện banner 1 chạm xử lý (không hiện cảnh báo quyền dán phiền phức).
   - **Share Extension trong TikTok:** Tự phân giải link rút gọn (`vt.tiktok.com`, `vm.tiktok.com`, `/t/...`) và xoá sạch mã tracking / thông tin người share.
   - **Hỗ trợ TikTok Slide ảnh (`/photo/`):** Xem lưới ảnh gốc không watermark, lưu hàng loạt tất cả ảnh về Photos, tải nhạc MP3 nền hoặc gửi thẳng từng ảnh vào **Sticker AI**.
   - **Tải MP4 & MP3:** Tải thẳng MP3 gốc từ TikTok hoặc tự trích `.m4a` offline từ video trong máy.
   - **Cắt đoạn MP3 / Làm nhạc chuông:** Chọn đoạn `15s`, `30s (Nhạc chuông)` hoặc tuỳ ý, nghe thử và xuất `.m4a` gửi sang **GarageBand** đặt nhạc chuông iPhone.
   - **Tách lời thoại AI (Speech-to-Text):** Chuyển tiếng nói trong video (Tiếng Việt / English) thành văn bản ngay trong app để copy/chia sẻ.
2. **Tạo GIF & Sticker động không nền (Tab 2)**
   - Cắt đoạn, tuỳ chỉnh FPS, độ nét, tốc độ, **Boomerang**, thêm **chữ meme**.
   - **Animated Cutout GIF:** Bật tách nền AI từng frame (Apple `Vision`) kèm viền sticker màu để tạo **GIF nhân vật động không nền** gửi thẳng Messenger / Zalo / Telegram / iMessage.
3. **Sticker AI & Chụp ảnh HD (Tab 3)**
   - Hỗ trợ chọn frame chính xác từng khung hình (`-1 frame / +1 frame`) từ video **hoặc** chọn thẳng ảnh từ Thư viện / TikTok Slide.
   - Tách nền **100% trên iPhone** bằng Apple `Vision` (`VNGenerateForegroundInstanceMaskRequest`, iOS 17+), tuỳ chỉnh viền, đổ bóng, chữ meme, xuất chuẩn **512×512 PNG trong suốt**.
   - **Chụp ảnh gốc HD:** Lưu nguyên khung hình độ phân giải gốc (không nén) về Photos.
4. **Kho Meme (Tab 4)**
   - Lưu trữ bền vững toàn bộ **GIF, Sticker, Ảnh HD và Âm thanh** đã tạo ngay trên iPhone, kèm bộ lọc theo loại & tìm kiếm.
   - 1 chạm **Copy lại** để dán gửi Messenger mọi lúc, xem GIF động toàn màn hình, nghe lại nhạc hoặc đưa ảnh HD sang tách nền Sticker AI.
5. **Lịch sử & Cài đặt (Tab 5)**
   - Quản lý các link sạch đã lọc (vuốt để xoá), bật/tắt Smart Clipboard, tự lưu Kho Meme, nhận diện giọng nói offline và tuỳ chọn API Cobalt tự host.

> **Tối ưu cho tài khoản Apple miễn phí:** Giữ đúng **2 App IDs** (`TikKit` + `TikKitShare`), vừa gọn giới hạn **3 App IDs** khi sideload bằng SideStore / AltStore.

---

## Cách cài thủ công qua Sideloadly (Windows)

Nếu không dùng SideStore, bạn vẫn có thể tải file `.ipa` mới nhất tại mục [Releases](https://github.com/onlyflan/TikKit/releases) rồi kéo thả vào [Sideloadly](https://sideloadly.io/) để cài.
