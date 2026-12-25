# Widget: xem và ghi chi tiêu nhanh

**Chưa ai thử trên iPhone thật.** Phần 3 là danh sách cần thử. Cài bản có widget theo
[cai-bang-sideloadly.md](spikes/cai-bang-sideloadly.md), cài đè lên bản cũ, rồi mở app một lần.

## 1. Có những gì

| Ở đâu | Có gì | Chạm vào thì |
|---|---|---|
| Màn hình chính, ô nhỏ | Đã chi hôm nay và tháng này | Mở màn ghi khoản mới |
| Màn hình chính, ô vừa | Như trên, thêm cột 7 ngày và 4 danh mục hay dùng | Chạm danh mục: mở màn ghi, chọn sẵn danh mục đó. Chạm chỗ khác: mở app |
| Màn hình khóa, ô chữ nhật | Đã chi hôm nay và tháng này | Mở màn ghi |
| Màn hình khóa, dòng trên đồng hồ | Đã chi hôm nay | Mở màn ghi |
| Màn hình khóa, ô tròn | Nút "+" | Mở màn ghi |
| Trung tâm điều khiển, hoặc hai nút tròn góc dưới màn hình khóa | Nút "Ghi chi tiêu" | Mở màn ghi |

Số trên widget chỉ tính khoản chi bằng tiền tệ chính, giống màn Tổng quan. Không khoản nào được lưu khi chỉ chạm
vào widget: bạn vẫn nhập số tiền và bấm Lưu.

## 2. Thêm vào iPhone

- **Màn hình chính:** nhấn giữ chỗ trống > **Sửa** > **Thêm tiện ích** > tìm tên app.
- **Màn hình khóa:** nhấn giữ màn hình khóa > **Tùy chỉnh** > **Màn hình khóa** > chạm vùng dưới đồng hồ > chọn app.
- **Nút tròn góc dưới màn hình khóa:** cũng ở màn đó, bấm dấu trừ để bỏ đèn pin hoặc máy ảnh, bấm dấu cộng rồi tìm app.
- **Trung tâm điều khiển:** vuốt xuống từ góc phải > dấu cộng góc trên trái > **Thêm điều khiển** > tìm app.

### Ai xem được số tiền

- Khi **khóa ứng dụng** đang bật, widget ghi "Đã ẩn" thay cho số tiền. Muốn hiện vẫn được:
  **Cài đặt > Hiện số tiền trên widget** trong app. Tắt mục này thì số tiền bị xóa khỏi chỗ widget đọc.
- iPhone cũng có mục riêng: **Cài đặt > Face ID & Mật mã > Cho phép truy cập khi bị khóa**. Tắt widget màn hình khóa
  ở đó thì iPhone che số tiền đến khi mở khóa.
- Xóa app thì iPhone có thể vẫn giữ tổng chi từng ngày của tháng này trong Keychain (không có tên khoản hay ghi chú).
  Muốn xóa hẳn, tắt **Hiện số tiền trên widget** trước khi xóa app.

## 3. Cần thử trên iPhone

Đánh dấu từng dòng, dòng nào sai thì chụp màn hình (che số tiền thật).

1. Cài đè xong, các khoản đã ghi trước đây **vẫn còn đủ**.
2. Sau khi mở app một lần, app có trong danh sách khi thêm tiện ích.
3. Ô nhỏ trên màn hình chính hiện đúng số "Đã chi tháng này" của màn Tổng quan.
4. Ghi một khoản nhỏ trong app, về màn hình chính: số trên widget đổi theo.
5. Chạm một danh mục trên ô vừa: app mở bàn phím số và đã chọn đúng danh mục.
6. Chạm nút "+" ở màn hình khóa và nút trong Trung tâm điều khiển: app mở màn ghi.
7. Bật khóa ứng dụng: widget đổi thành "Đã ẩn". Chạm widget: app hỏi khóa trước, rồi mới mở màn ghi.
8. Để máy khóa, trả một khoản bằng Apple Pay (nếu đã đặt tự động ghi): số trên widget đổi theo.
9. Sáng hôm sau, chưa mở app: "Hôm nay" về 0.

**Nếu widget không hiện số** ("Chưa có số liệu" dù đã mở app): chụp dòng **Widget data** ở cuối phần Cài đặt trong app.
Nút "+" vẫn dùng được. "Keychain OK, app only" nghĩa là app ghi được nhưng widget không đọc được chỗ đó.

**Nếu app không có trong danh sách tiện ích, hoặc widget trống trơn:** nhiều khả năng iPhone không cho phần widget chạy
với Apple ID miễn phí. App vẫn dùng bình thường.

**Nếu Sideloadly không cài được:** cài file `ExpenseApp-sideload-no-widgets.ipa` (tải ở cùng trang Actions), hoặc chọn
**Remove App Extensions** trong Advanced Options rồi cài lại. App chạy như cũ, không có widget.
**Đừng cài lại bản .ipa cũ hơn** và **đừng xóa app trên iPhone**: cả hai đều làm mất các khoản đã ghi.
