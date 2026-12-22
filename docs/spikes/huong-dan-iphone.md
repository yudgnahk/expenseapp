# Hướng dẫn chạy spike tuần 1 trên iPhone

Dành cho chủ dự án. Mất khoảng 45 phút, cộng thời gian chờ có giao dịch thật.
Kết quả ghi vào bảng trong [week1.md](week1.md) (tiếng Anh, điền ngắn là được).

**Trước khi gửi kết quả cho ai:** che số tài khoản, số thẻ, họ tên, số dư.
Spike log lưu nguyên văn thông báo trên máy, nên luôn xem lại trước khi chia sẻ.

## 0. Chuẩn bị (một lần)

1. Cần: Mac có Xcode bản mới, iPhone chạy iOS 27, tài khoản Apple Developer **trả phí**
   (tài khoản miễn phí không ký được App Group, spike 1, 2 và 6 cần App Group).
   **Chưa có tài khoản trả phí, hoặc Mac không có Xcode:** cài bản build sẵn bằng Sideloadly theo
   [cai-bang-sideloadly.md](cai-bang-sideloadly.md), rồi bỏ qua phần 0 này.
2. Trên Mac: `brew install xcodegen swiftlint`, rồi trong repo:
   ```sh
   git fetch origin && git checkout week1/ios-spikes
   cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig   # điền DEVELOPMENT_TEAM
   cd ios && xcodegen generate && open ExpenseApp.xcodeproj
   ```
3. iPhone: cắm cáp, bật **Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển** (Developer Mode), khởi động lại máy.
4. Trong Xcode chọn iPhone làm đích, scheme **ExpenseApp**, cấu hình **Debug**, bấm Run (⌘R).
   Nếu báo lỗi ký: Signing & Capabilities > chọn Team, để Xcode tự tạo App Group.
5. Mở app: **Cài đặt > Developer > Week 1 spikes**. Màn này chỉ có trong bản Debug.

Mở app một lần trước khi làm spike 1 và 2, để iOS thấy các hành động "Spike: …" trong Phím tắt.

## Spike 1: tự ghi từ thông báo ngân hàng (iOS 27)

Câu hỏi: iOS 27 có cho Phím tắt chạy khi có thông báo của app ngân hàng không, có chạy mà không hỏi lại không, có đọc được tiêu đề và nội dung không, có chạy khi máy khoá không.

1. Mở **Phím tắt > Tự động hoá > +** (New Automation).
2. Kéo xem danh sách trình kích hoạt. Tìm mục về thông báo (có thể tên là
   "Thông báo" / "Notification" / "Khi nhận thông báo từ ứng dụng").
   - **Không có mục nào như vậy:** ghi "không có trigger" vào bảng, chụp màn hình danh sách, bỏ qua các bước dưới.
3. Chọn app ngân hàng hoặc ví (ví dụ app ngân hàng chính, một ví điện tử). Chọn **Chạy ngay** (Run Immediately) nếu có, tắt "Thông báo khi chạy".
4. Thêm hành động **Spike: Log Bank Notification**. Gán:
   Title = tiêu đề thông báo, Body = nội dung thông báo, App = tên app
   (bấm vào ô, chọn biến "Đầu vào phím tắt" / Shortcut Input rồi chọn trường tương ứng).
   Nếu không có trường tiêu đề/nội dung để chọn, ghi lại điều đó.
5. Tạo một giao dịch nhỏ thật (chuyển 10.000đ giữa hai tài khoản của mình) **khi app đang mở**, rồi lặp lại **khi app đóng**, rồi **khi máy khoá**.
6. Mở app > Week 1 spikes > **1. Bank notification automation**. Mỗi lần chạy hiện một dòng: số tiền đoán được, `app_state`, `protected_data` (false nghĩa là máy đang khoá).
7. Lặp lại với 3 đến 4 ngân hàng hoặc ví anh dùng. Ghi: có chạy không, có hỏi xác nhận không, số tiền đúng không, chạy khi khoá không.

## Spike 2: tự ghi từ Apple Pay

1. **Phím tắt > Tự động hoá > + > Giao dịch** (Transaction / Wallet).
2. Chọn thẻ trong Wallet (thẻ ngân hàng Việt Nam nếu có), để mọi cửa hàng. Chọn **Chạy ngay**.
3. Thêm hành động **Spike: Log Apple Pay**, gán Amount, Merchant, Card or Pass, Name từ Đầu vào phím tắt.
4. Thanh toán thật bằng Apple Pay một món nhỏ (cà phê). Nếu được, thử cả khi máy khoá (iPhone thường mở bằng Face ID để thanh toán, nên chủ yếu xem app đang tắt có ghi được không).
5. Mở **2. Apple Pay automation** trong app: xem số tiền, tên cửa hàng, thẻ có đúng không, và giao dịch có vào danh sách chính không (ghi chú "[spike applepay]").

## Spike 4: giọng nói tiếng Việt

1. Mở **4. Vietnamese speech**. Cho phép micro và nhận dạng giọng nói.
2. Dòng "On device" cho biết vi-VN có chạy trên máy được không. Ghi lại.
3. Bật **On-device only**. Đọc từng câu trong danh sách "Read these one at a time":
   bấm **Start recording**, đọc tự nhiên, bấm **Stop and transcribe**.
   Xem văn bản nhận được và **Amounts found** có đúng số tiền không.
4. Tắt **On-device only** và đọc lại 2 đến 3 câu để so với nhận dạng qua máy chủ Apple.
5. Bật chế độ máy bay và đọc 1 câu, để biết có cần mạng không.

## Tuỳ chọn: spike 3 và 6 trên máy thật

- **3. Receipt and screenshot OCR:** bấm **Run the 8 built-in samples**, rồi chọn vài hoá đơn hoặc ảnh chụp màn hình chuyển khoản thật bằng **Pick receipts or transfer screenshots**. Ghi số ảnh đoán đúng số tiền. Ảnh không rời khỏi máy.
- **6. Shared database:** bấm **Two connections, 2 x 300 writes**, ghi thời gian và có lỗi không.

## Gửi kết quả

Trong màn Week 1 spikes bấm **Share all results as text**, lưu vào Ghi chú, che thông tin cá nhân, rồi điền bảng trong `week1.md` hoặc dán phần đã che cho Claude.
