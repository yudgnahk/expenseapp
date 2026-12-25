# Cài app lên iPhone bằng Sideloadly (không cần Xcode, không cần tài khoản trả phí)

Dành cho chủ dự án. GitHub build sẵn file `.ipa`, bạn tự ký và cài bằng
[Sideloadly](https://sideloadly.io) với một Apple ID miễn phí. Mac không cần Xcode,
chỉ cần vài trăm MB trống cho Sideloadly và file cài.

**Chưa ai thử các bước này trên iPhone thật.** Nếu bước nào khác với hướng dẫn,
chụp màn hình (che email, tên) và gửi lại để sửa tài liệu.

## Bản này khác bản Debug chạy từ Xcode thế nào

- Có màn **Cài đặt > Developer > Week 1 spikes** và các hành động
  "Spike: Log Bank Notification", "Spike: Log Apple Pay" trong Phím tắt.
- Không có Sign in with Apple và App Attest: Apple ID miễn phí không ký được hai quyền này.
- Có kèm widget. Widget xin một quyền là App Group, chỉ để nhận số liệu từ app
  ([huong-dan-widget.md](../huong-dan-widget.md)). Không có quyền này thì app vẫn chạy như cũ.
- Cơ sở dữ liệu nằm trong thư mục riêng của app thay vì App Group. Spike 1 và 2 vẫn chạy được,
  vì hành động Phím tắt chạy ngay trong app. Spike 6 chỉ thử hai kết nối trong cùng một app,
  chưa thử được app với widget hay extension (cần tài khoản trả phí).
- Không nối với máy chủ: app chỉ chạy trên máy.

## 1. Tải file .ipa

1. Mở repo trên GitHub > tab **Actions** > workflow **sideload-ipa**.
2. Chọn lần chạy mới nhất có dấu tick xanh. Nếu chưa có, bấm **Run workflow**
   (nút này chỉ hiện khi workflow đã nằm trên nhánh `main`; trước đó mỗi lần đẩy lên nhánh
   `sideload/...` sẽ tự build).
3. Kéo xuống mục **Artifacts**, tải **ExpenseApp-sideload-ipa**. Phải đăng nhập GitHub mới tải được.
4. Giải nén file zip vừa tải, được `ExpenseApp-sideload.ipa`. File này giữ 14 ngày.

## 2. Cài Sideloadly trên Mac (một lần)

1. Tải Sideloadly cho macOS từ trang chính thức sideloadly.io, cài như app thường.
2. Lần đầu mở, nếu macOS hỏi quyền điều khiển "System Events" hoặc Mail, cho phép.

## 3. Apple ID dùng để ký

Nên tạo một Apple ID phụ chỉ để ký app, không dùng Apple ID chính.
Chỉ nhập Apple ID và mật khẩu vào Sideloadly trên Mac của bạn, **không gửi vào chat,
không ghi vào repo**. Nếu Apple ID có xác thực hai bước, Sideloadly sẽ hỏi mã.

Giới hạn của Apple ID miễn phí: app chạy được 7 ngày, tối đa 3 app tự cài cùng lúc,
tối đa 10 App ID mới trong 7 ngày. Bản có widget dùng 2 App ID (app và widget).

## 4. Cài lên iPhone

1. Cắm iPhone vào Mac bằng cáp, mở khoá iPhone, bấm **Tin cậy** máy tính này nếu được hỏi.
2. Trong Sideloadly: chọn iPhone ở ô thiết bị, nhập Apple ID, kéo file `ExpenseApp-sideload.ipa`
   vào cửa sổ, bấm **Start**.
3. Nếu Sideloadly báo Bundle ID đã có người dùng, đặt một Bundle ID riêng trong phần tuỳ chọn
   nâng cao, ví dụ thêm đuôi tên bạn tự nghĩ. Ghi lại Bundle ID đó và lần sau dùng đúng nó.
4. Trong phần tuỳ chọn nâng cao (Advanced Options), **đừng** chọn **Remove App Extensions**: chọn mục này thì app
   không có widget. Chỉ dùng nó khi cài bị lỗi vì widget (extension). App và số liệu đã ghi vẫn như cũ.
   Có thể dùng file `ExpenseApp-sideload-no-widgets.ipa` thay cho cách này: cùng app đó, bỏ sẵn widget.
5. Chờ đến khi Sideloadly báo xong.

**Không cài bản .ipa cũ đè lên bản mới.** Từ bản có ngân sách và khoản định kỳ, app có thêm bảng dữ liệu. Các bản làm
trước đó không biết những bảng này và sẽ xoá hết khoản đã ghi khi mở. Cài bản mới đè lên bản cũ thì dữ liệu vẫn còn.
Muốn chắc hơn, vào **Cài đặt** trong app xuất file CSV trước khi cài.

## 5. Mở app lần đầu trên iPhone

1. Bật **Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển** (Developer Mode), khởi động lại máy,
   rồi xác nhận bật. Mục này thường chỉ hiện sau khi đã cài app tự ký.
2. Vào **Cài đặt > Cài đặt chung > Quản lý VPN & thiết bị**, chọn email Apple ID đã dùng để ký, bấm **Tin cậy**.
3. Mở app một lần. Từ đây làm theo [huong-dan-iphone.md](huong-dan-iphone.md) từ spike 1,
   bỏ qua phần 0 (Chuẩn bị bằng Xcode).

## 6. Ký lại sau 7 ngày

App sẽ không mở được sau 7 ngày. Cắm lại iPhone, mở Sideloadly, cài lại **cùng file .ipa,
cùng Apple ID, cùng Bundle ID** thì app được ghi đè và giữ dữ liệu. Sideloadly cũng có tuỳ chọn
tự làm mới khi cài (cần Mac bật và iPhone cùng Wi-Fi hoặc cắm cáp).

Khi có bản build mới, tải .ipa mới và cài đè theo cách trên.

## Chưa kiểm tra

- Cài file .ipa này lên iPhone bằng Sideloadly: chưa ai thử.
- Các tự động hoá Phím tắt đã tạo cho spike 1 và 2 có còn chạy sau khi ký lại hoặc cài bản mới không.
  Nếu Bundle ID đổi thì gần như chắc chắn phải tạo lại. Sau mỗi lần ký lại, tạo một giao dịch nhỏ
  và xem màn spike có thêm dòng mới không, rồi ghi vào [week1.md](week1.md).
