# TikKit — Tool TikTok cá nhân cho iOS (Link sạch, GIF & AI Sticker)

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

> Từ lần build sau trở đi: khi có bản mới, bạn chỉ cần bật VPN của SideStore (StosVPN/WireGuard) → mở **SideStore → My Apps** → bấm **Update** là lên bản mới ngay trên iPhone, không cần cắm máy tính!

---

## Tính năng chính

1. **Share Extension ngay trong app TikTok**
   - Đang xem TikTok → bấm **Chia sẻ → Thêm (...) → TikKit**.
   - Tự phân giải link rút gọn (`vt.tiktok.com`, `vm.tiktok.com`, `/t/...`) và **xoá toàn bộ tham số tracking / thông tin người share**.
   - 1 chạm **Copy Link Sạch** quay lại ngay, hoặc **Mở TikKit** để tải video tạo GIF/Sticker.
2. **Tạo GIF động từ video (Link TikTok hoặc Thư viện ảnh)**
   - Cắt đoạn (0.3s – 12s), chọn nhanh `+2s / +3s / +5s / +8s`.
   - Tuỳ chỉnh FPS (10/12/15/20), độ nét (320p/480p/640p), tốc độ (0.5x–2x), hiệu ứng **Boomerang**, thêm **chữ meme**.
   - 1 chạm **Copy GIF → dán thẳng vào Messenger / Zalo / Telegram / iMessage** hoặc lưu GIF động giữ nguyên chuyển động vào Ảnh.
3. **Tạo Sticker từ 1 frame bất kỳ với AI tách nền On-Device**
   - Trình chọn frame chính xác từng khung hình (`-1 frame / +1 frame`).
   - Tách nền **100% trên iPhone** bằng Apple `Vision` (`VNGenerateForegroundInstanceMaskRequest`, iOS 17+) — không tốn server, không gửi ảnh ra ngoài.
   - Tuỳ chỉnh **viền trắng/màu kiểu sticker**, đổ bóng, thêm chữ meme, xuất chuẩn **512×512 PNG trong suốt**.
   - 1 chạm **Copy Sticker PNG** dán thẳng vào Messenger/Zalo/Telegram, hoặc lưu vào Ảnh để nhấn giữ thêm vào **bàn phím Sticker iOS / iMessage**.
4. **Tối ưu cho tài khoản Apple miễn phí (2 App IDs)**
   - Chỉ gồm đúng 2 target (`TikKit` + `TikKitShare`), vừa gọn giới hạn **3 App IDs** khi sideload bằng tài khoản Apple thường.

---

## Cách cài thủ công qua Sideloadly (Windows)

Nếu không dùng SideStore, bạn vẫn có thể tải file `.ipa` mới nhất tại mục [Releases](https://github.com/onlyflan/TikKit/releases) rồi kéo thả vào [Sideloadly](https://sideloadly.io/) để cài.
