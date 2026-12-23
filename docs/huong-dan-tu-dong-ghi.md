# Tự ghi chi tiêu và nhắc trả thẻ từ thông báo

Dành cho chủ dự án và người dùng thử. **Chưa ai chạy các bước này trên iPhone thật.**
Tên nút theo iOS 27 bản tiếng Anh; bản tiếng Việt có thể dịch khác một chút.

Trước khi gửi ảnh chụp hay nội dung thông báo cho ai: che số thẻ, số tài khoản, họ tên, số dư.

## App làm gì

- Phím tắt chuyển thông báo của app ngân hàng, ví và app mua sắm vào app. App đọc ngay trên iPhone.
- Thông báo chi tiêu hoặc tiền vào: ghi thành giao dịch.
- Thông báo sao kê: ghi dư nợ, số tối thiểu và hạn trả, rồi nhắc lúc 9:00 trước hạn 3 ngày, 1 ngày và đúng ngày.
- Thông báo trả nợ thẻ: trừ vào dư nợ, trả đủ thì ngừng nhắc.
- Quảng cáo, bảo trì, đăng nhập: bỏ qua, xem lại được trong 30 ngày. Mã xác thực (OTP): không lưu.
- Không đọc được: hỏi bạn, ở **Cài đặt > Thông báo đã nhận**.
- Apple Pay và ngân hàng cùng báo một khoản: gộp thành một. Bấm vào khoản đó để tách lại nếu gộp sai.

iPhone 15 Pro trở lên có bật Apple Intelligence thì app dùng thêm Apple Intelligence để đọc mẫu lạ.
Máy khác, ví dụ iPhone 13 Pro, chạy đủ mọi tính năng bằng bộ quy tắc, chỉ là hỏi bạn nhiều hơn.

## 1. Thử nhanh, chưa cần thông báo thật

1. Cài app (xem [spikes/cai-bang-sideloadly.md](spikes/cai-bang-sideloadly.md)) và mở một lần.
2. Mở app **Phím tắt**, bấm **+**, thêm hành động **Ghi thông báo** (Log notification) của app.
3. Điền Ứng dụng là `HSBC`, Nội dung là câu dưới, nhớ đổi hạn trả thành một ngày trong tháng tới:
   `Statement date 01-01-2027 of your HSBC credit card X1234 Statement balance: VND1,500,000 Min payment: VND100,000 Due date: 20-01-2027`
4. Bấm chạy, rồi mở app: màn Tổng quan phải hiện thẻ ••1234 với 1.500.000 ₫.
5. Đổi Nội dung thành `Thẻ *5678 chi tiêu 45.000 VND tại PHO SO 8` và chạy lại: phải có một khoản chi 45.000 ₫.

### Thử cả tự động hoá bằng một thông báo giả

Dùng app **Lời nhắc** (Reminders) của iPhone thay cho app ngân hàng:

1. Làm phần 2 bên dưới, nhưng ở bước chọn app thì chọn **Lời nhắc**.
2. Trong app Lời nhắc, tạo một lời nhắc có tiêu đề `Thẻ *5678 chi tiêu 46.000 VND tại PHO SO 8`, hẹn giờ sau 2 phút, rồi khoá máy.
3. Khi thông báo hiện, mở app: phải có khoản chi 46.000 ₫. **Cài đặt > Tự ghi từ thông báo** hiện giờ nhận gần nhất.
4. Tạo lời nhắc thứ hai với câu `Ma OTP cua ban la 482913`: app không được lưu gì.
5. Xong thì đổi app trong tự động hoá từ Lời nhắc sang app ngân hàng, và xoá các khoản thử.

Nếu không chọn được Lời nhắc, chọn một app nhắn tin và nhờ người khác gửi đúng câu đó.

### Khi cài đè lên bản cũ

Bản này cùng Bundle ID với bản thử tuần 1. Ký bằng cùng Apple ID và cùng Bundle ID thì iPhone ghi đè
bản cũ và giữ dữ liệu trong app; đừng xoá app trước, vì xoá là mất dữ liệu. Hai hành động "Spike: ..."
vẫn còn, nhưng chúng chỉ ghi vào màn thử: muốn tự ghi chi tiêu thì đổi sang hành động **Ghi thông báo**.

## 2. Bật tự động cho thông báo thật

Mở **Cài đặt > Tự ghi từ thông báo** trong app và bấm nút. Khi chưa có link phím tắt làm sẵn, nút mở
một phím tắt trống và bạn làm tay:

1. Thêm trình kích hoạt **Automation > Notification**, chọn các app ngân hàng, ví và mua sắm (chọn nhiều app một lần được).
2. Thêm hành động **Ghi thông báo** của app.
3. Điền Tiêu đề, Phụ đề, Nội dung, Ứng dụng từ biến **Notification**.
4. Bật tự động hoá, tắt **Confirm Before Run**.
5. Trong **Info > Privacy** của phím tắt, bật **Allow Running When Locked**.
6. **Cài đặt iPhone > Thông báo**: đặt **Show Previews** là **Always** cho các app đó, nếu không thì khi máy khoá nội dung bị ẩn.
7. Quay lại app, bấm **Cho phép nhắc**.

Apple Pay: làm tương tự với trình kích hoạt **Transaction** và hành động **Ghi thanh toán Apple Pay**.

App không tự làm thay các bước này được: iOS bắt buộc người dùng tự chọn app và tự bật.

## 3. Làm link cài sẵn (chủ dự án, một lần, khi app có bundle id chính thức)

1. Trên iPhone đã chạy tốt phần 2, mở phím tắt đó, bấm **Chia sẻ > Sao chép liên kết iCloud**.
2. Điền link vào `NOTIFICATION_SHORTCUT_URL` (và `APPLE_PAY_SHORTCUT_URL`) trong `ios/Config/Base.xcconfig`.
3. Từ bản build sau, nút trong app thành **Thêm phím tắt**: người dùng chỉ còn thêm, chọn app và bật lên.

Link gắn với bundle id của app. Sideloadly có thể đổi bundle id, nên link làm từ bản Sideloadly
có thể không dùng được cho bản chính thức; khi đó làm lại link.

## 4. Mẫu ngân hàng

| Ngân hàng | Sao kê | Giao dịch |
|---|---|---|
| HSBC | Khớp một ảnh chụp danh sách tin trong app ngân hàng. Chữ trên thông báo đẩy có thể khác. | Chưa có mẫu thật |
| Ngân hàng khác | Đọc theo từ khoá chung, app nhờ bạn xác nhận số | Đọc theo từ khoá chung, chưa có mẫu thật |

Muốn thêm một ngân hàng: chụp thông báo trên **màn hình khoá** (không phải trong app ngân hàng), che thông tin riêng.
Khi đưa vào repo thì đổi hết số thẻ, số tiền, ngày; repo này công khai.

## Chưa kiểm tra

- Toàn bộ các bước trên iPhone thật, gồm chạy khi máy khoá và khi app đã tắt.
- Biến Notification có đưa đủ tiêu đề, nội dung và tên app vào hành động của app không.
- Đọc bằng Apple Intelligence (cần iPhone 15 Pro trở lên).
- Trình kích hoạt Notification có nhận thông báo của app Lời nhắc không.
- Tự động hoá đã tạo có còn chạy sau khi cài đè hoặc ký lại không.
- Link iCloud còn giữ tự động hoá và hành động của app sau khi người khác thêm.
