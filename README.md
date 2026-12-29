# TikKit — Tool TikTok cá nhân cho iOS (Link sạch, GIF & AI Sticker)

Ứng dụng iOS native (SwiftUI, iOS 17+) dùng cá nhân — tích hợp **Share Extension** chạy trực tiếp từ nút *Chia sẻ* trong app TikTok, tự động đóng gói file `.ipa` qua **GitHub Actions (macOS)** mà không cần máy Mac.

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

## Cách lấy file `TikKit.ipa` (Không cần Mac)

1. Push repo này lên GitHub (public hoặc private đều được).
2. Vào tab **Actions** → chọn workflow **Build iOS IPA** → bấm **Run workflow** (hoặc tự chạy mỗi khi push nhánh `main`).
3. Sau khoảng 2–3 phút, mở lần chạy xanh mới nhất → kéo xuống mục **Artifacts** → tải **TikKit-iOS-IPA** rồi giải nén ra file `TikKit.ipa`.

---

## Cách cài `TikKit.ipa` lên iPhone (iOS 17+)

### Cách 1: SideStore (Khuyên dùng — tự gia hạn ngay trên iPhone qua Wi-Fi)
1. Cài **SideStore** lên iPhone lần đầu bằng máy tính Windows (theo hướng dẫn tại `sidestore.io`).
2. Tải `TikKit.ipa` về ứng dụng **Tệp (Files)** trên iPhone.
3. Mở **SideStore** → tab **My Apps** → bấm dấu **`+`** → chọn `TikKit.ipa` → chọn **Keep App Extensions** (để giữ Share Extension trong TikTok!).
4. Vào **Cài đặt iPhone → Cài đặt chung → Quản lý VPN & Thiết bị** → Tin cậy tài khoản Apple ID của bạn.

### Cách 2: Sideloadly (Windows — nhanh nhất)
1. Cài [Sideloadly](https://sideloadly.io/) trên Windows và cắm cáp kết nối iPhone.
2. Kéo thả file `TikKit.ipa` vào Sideloadly, đăng nhập Apple ID, bấm **Start**.
3. Trên iPhone bật **Chế độ nhà phát triển** (*Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển*) và Tin cậy chứng chỉ.

> **Mẹo dùng với Messenger:** Sau khi tạo GIF hoặc Sticker trong TikKit, bấm nút **Copy GIF** hoặc **Copy Sticker**, chuyển sang khung chat Messenger/Zalo, chạm vào ô nhập chữ rồi bấm **Dán (Paste)** để gửi trực tiếp!
