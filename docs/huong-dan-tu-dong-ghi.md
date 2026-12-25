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
3. Khi thông báo hiện, mở app: phải có khoản chi 46.000 ₫. **Cài đặt > Tự động ghi** hiện giờ nhận gần nhất.
4. Tạo lời nhắc thứ hai với câu `Ma OTP cua ban la 482913`: app không được lưu gì.
5. Xong thì đổi app trong tự động hoá từ Lời nhắc sang app ngân hàng, và xoá các khoản thử.

Nếu không chọn được Lời nhắc, chọn một app nhắn tin và nhờ người khác gửi đúng câu đó.

### Khi cài đè lên bản cũ

Bản này cùng Bundle ID với bản thử tuần 1. Ký bằng cùng Apple ID và cùng Bundle ID thì iPhone ghi đè
bản cũ và giữ dữ liệu trong app; đừng xoá app trước, vì xoá là mất dữ liệu,
và đừng cài bản cũ hơn đè lên bản mới, vì bản cũ có thể xoá dữ liệu. Hai hành động "Spike: ..."
vẫn còn, nhưng chúng chỉ ghi vào màn thử: muốn tự ghi chi tiêu thì đổi sang hành động **Ghi thông báo**.

## 2. Bật tự động cho thông báo và Apple Pay thật

Mở **Cài đặt > Tự động ghi** trong app, chọn **Apple Pay** (ít bước nhất) hoặc **Thông báo ngân hàng**.
App dẫn qua ba trang: thêm phím tắt, bật lên, chạy thử.

Khi bản cài chưa có link phím tắt làm sẵn (phần 3), trang đầu là các bước làm tay:

1. Bấm **Mở app Phím tắt**, đặt tên đúng như app ghi: `ExpenseApp Apple Pay` hoặc `ExpenseApp Bank`. Nút chạy thử tìm phím tắt theo tên này.
2. Thêm trình kích hoạt:
   - Apple Pay: **Automation > Transaction**, để mọi thẻ.
   - Thông báo: **Automation > Notification**, chọn các app ngân hàng, ví và mua sắm (chọn nhiều app một lần được). Nếu danh sách có app Ví (Wallet) của Apple thì đừng chọn: Apple Pay đã có phím tắt riêng.
3. Thêm hành động của app ngay bên dưới:
   - Apple Pay: **Ghi thanh toán Apple Pay**, điền Số tiền, Cửa hàng, Thẻ.
   - Thông báo: **Ghi thông báo**. Ô **Thông báo** có thể tự điền; nếu trống thì chọn biến **Notification**. Bấm mũi tên và điền thêm Tiêu đề, Phụ đề, Nội dung, Ứng dụng.
4. Thông báo: trong **Info > Privacy** của phím tắt, bật **Allow Running When Locked**.
5. Bật **Automation**, tắt **Confirm Before Run**, quay lại app và bấm **Đã bật, chạy thử**.
6. App xin quyền gửi thông báo, chạy phím tắt một lần rồi báo **Đã kết nối**. Lần chạy này không ghi khoản nào.
   iPhone có hỏi quyền thì chọn **Always Allow**.
7. Thông báo: trong **Cài đặt iPhone > Thông báo**, đặt **Show Previews** là **Always** cho các app đó, nếu không thì khi máy khoá nội dung bị ẩn.

App không tự làm thay các bước này được: iOS bắt buộc người dùng tự chọn app và tự bật.

### Khi thiếu thông tin

- Chạy mà mọi ô đều trống: app coi là chạy thử, không ghi gì và báo **Đã kết nối**. Nếu bạn vừa trả tiền thật mà thấy câu này,
  nghĩa là Ví không gửi gì cho phím tắt; app không phân biệt được hai trường hợp, nên câu báo nhắc bạn tự thêm khoản đó.
- Apple Pay thiếu số tiền: app hỏi ngay bằng một thông báo và giữ khoản đó ở **Cài đặt > Thông báo đã nhận**.
- Apple Pay thiếu tên cửa hàng: app vẫn ghi, đánh dấu **Cần xem**. Thông báo của ngân hàng tới sau thì app tự điền tên.
- Thông báo ngân hàng đến mà không có nội dung: màn **Tự động ghi** nhắc bật Show Previews.

### Số lần bấm, tính từ lúc mở phần hướng dẫn

| | Có link sẵn | Làm tay |
|---|---|---|
| Apple Pay | khoảng 7: Thêm phím tắt, Add Shortcut, mở phím tắt, bật Automation, về app, Đã bật, Always Allow | khoảng 20 |
| Thông báo | khoảng 9, cộng một lần cho mỗi app ngân hàng | khoảng 25 |

Lần đầu có thêm một lần cho phép app gửi thông báo. Đây là số đếm trên thiết kế, chưa đo trên iPhone.
Bỏ được nữa thì không: thêm, bật, chọn app và cho phép là phần iOS bắt người dùng tự bấm.

## 3. Làm link cài sẵn (chủ dự án)

Làm một lần cho mỗi phím tắt, trên iPhone đã chạy tốt phần 2:

1. Mở phím tắt, kiểm tra tên đúng là `ExpenseApp Apple Pay` hoặc `ExpenseApp Bank`. Với thông báo, điền đủ cả năm ô, để chỗ nào iOS không đưa nội dung vào thì còn ô khác.
2. Bấm **Chia sẻ > Sao chép liên kết iCloud** (Share > Copy iCloud Link). Ai có link đều xem được phím tắt, nên kiểm tra trong đó không có gì riêng.
3. Điền link vào `APPLE_PAY_SHORTCUT_URL` và `NOTIFICATION_SHORTCUT_URL` trong `ios/Config/Base.xcconfig`, viết theo mẫu `https:/$()/www.icloud.com/shortcuts/...`.
4. Build lại: trang đầu của hướng dẫn thành nút **Thêm phím tắt**.
5. Xoá phím tắt cũ trên máy, thêm lại từ link rồi thử, vì phím tắt làm sẵn có thể xử lý quyền khác phím tắt làm tay (xem **Chưa kiểm tra**).

**Đổi bundle id thì phải làm lại link.** Phím tắt lưu hành động kèm bundle id của app, nên link làm từ bản Sideloadly chỉ chạy
với bản cài có đúng bundle id đó. Sideloadly có thể tự đổi bundle id khi ký: xem mục Bundle ID trong Sideloadly và giữ nguyên nó ở mọi lần cài.
Đây là suy luận từ cách iOS nhận diện hành động, chưa thử. Đổi tên app cũng phải làm lại, vì nút chạy thử tìm phím tắt theo tên app.

Phím tắt mang biểu tượng của app là nhờ bản cài có biểu tượng. Bản này có một biểu tượng tạm tự vẽ (`ios/scripts/make-icon.py`).

## 4. Mẫu ngân hàng

| Ngân hàng | Sao kê | Giao dịch |
|---|---|---|
| HSBC | Khớp một ảnh chụp danh sách tin trong app ngân hàng. Chữ trên thông báo đẩy có thể khác. | Chưa có mẫu thật |
| Techcombank | Chưa có mẫu thật | Khớp một thông báo chi tiêu thẻ trên màn hình khoá: đọc được số tiền, 4 số cuối thẻ, giờ và cửa hàng. Tên cửa hàng kiểu `PAYOO*TENCUAHANG_1234` được thay bằng tên từ Apple Pay khi hai bên cùng báo một khoản. |
| Ngân hàng khác | Đọc theo từ khoá chung, app nhờ bạn xác nhận số | Đọc theo từ khoá chung, chưa có mẫu thật |

Muốn thêm một ngân hàng: chụp thông báo trên **màn hình khoá** (không phải trong app ngân hàng), che thông tin riêng.
Khi đưa vào repo thì đổi hết số thẻ, số tiền, ngày; repo này công khai.

## Chưa kiểm tra

- Toàn bộ các bước trên iPhone thật, gồm chạy khi máy khoá và khi app đã tắt.
- Ô **Thông báo** nhận được chữ gì khi gắn cả biến Notification: Apple không ghi, và App Intents không có kiểu dữ liệu riêng cho thông báo.
  Cách thử: làm một phím tắt chỉ điền ô đó, cho chạy với một thông báo app không đọc được, rồi xem ở **Thông báo đã nhận**.
- Bốn ô riêng có nhận đủ tiêu đề, nội dung và tên app không. App khác đang làm theo cách này.
- **Always Allow** có được nhớ với phím tắt thêm từ link không. Một lập trình viên báo trên diễn đàn Apple (iOS 18, thread 850369)
  rằng phím tắt làm sẵn cứ hỏi lại, còn phím tắt làm tay thì không. Thử: thêm từ link, chọn Always Allow, rồi trả tiền hai lần.
- Chạy tay một phím tắt có trình kích hoạt thì các ô có thật sự trống không, và nút chạy thử có quay lại app không.
- Đọc bằng Apple Intelligence (cần iPhone 15 Pro trở lên).
- Trình kích hoạt Notification có nhận thông báo của app Lời nhắc không.
- Tự động hoá đã tạo có còn chạy sau khi cài đè hoặc ký lại không.
- Link iCloud còn giữ tự động hoá và hành động của app sau khi người khác thêm.
