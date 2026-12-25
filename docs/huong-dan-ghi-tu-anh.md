# Ghi khoản chi từ ảnh chụp màn hình và ảnh hóa đơn

Dành cho chủ dự án và người dùng thử. **Chưa ai chạy các bước này trên iPhone thật.**
Tên menu theo iOS tiếng Việt; máy của bạn có thể ghi khác một chút.

## App làm gì

- Đọc chữ trong ảnh **ngay trên iPhone** bằng bộ đọc chữ có sẵn của iOS, rồi dùng quy tắc để tìm số tiền đã trả.
  Không tốn lượt AI, không cần mạng, máy không có Apple Intelligence vẫn chạy.
- Không lưu ảnh, không lưu chữ đọc được, không gửi đi đâu. Màn hình có mã xác thực (OTP) thì bỏ qua cả ảnh.
- Đúng một khoản, và màn hình nói rõ là đã thành công: phím tắt ghi luôn và báo số tiền.
- Hóa đơn, giỏ hàng, sao kê (không nói bạn đã trả chưa), nhiều khoản, nhiều con số có thể đúng, giao dịch chưa xong, nạp ví, rút tiền hay trả nợ thẻ: chưa ghi gì, app mở ra để bạn chọn.
- Tiền của nước mà app chưa hỗ trợ (ví dụ HK$, Rp): không đọc thành đồng; bạn tự nhập.
- Khoản đã có trong app (từ thông báo, Apple Pay, gõ tay hoặc ảnh trước) được đánh dấu và không chọn sẵn.

Ảnh chụp do phím tắt tạo ra chỉ đi vào app. Nó không vào thư viện Ảnh, trừ khi bạn tự thêm bước lưu ảnh vào phím tắt.

## Bài thử ngắn trên iPhone

Không cần gửi ảnh cho ai. Muốn báo lỗi thì ghi lại: loại màn hình, số đúng, số app đọc ra.

1. **Chọn ảnh trong app.** Bấm **Ghi**, chọn **Ảnh**, chọn một ảnh chụp màn hình chuyển khoản đã thành công.
   Đúng khi: hiện số tiền đã chuyển, không phải số dư hay phí. Bấm **Ghi**.
2. **Chọn lại đúng ảnh đó.** Đúng khi: hiện "Đã ghi rồi" (hoặc "Có thể đã ghi" nếu ảnh không có giờ) và không chọn sẵn.
3. **Một ảnh hóa đơn giấy** có tiền khách đưa và tiền thối. Đúng khi: lấy tổng tiền.
4. **Một ảnh lịch sử giao dịch** có nhiều khoản. Đúng khi: hiện đủ các khoản, tiền vào có nhãn riêng, bạn tắt bớt được trước khi ghi.
5. **Phím tắt.** Làm theo **Cài đặt > Ghi từ màn hình** trong app, rồi mở một giao dịch đã xong và chạm hai lần vào mặt sau máy.
   Lần đầu iOS hỏi quyền, chọn **Luôn cho phép**. Đúng khi: hiện "Đã ghi ..." mà không phải mở app.
6. **Phím tắt trên màn hình lịch sử giao dịch.** Đúng khi: app tự mở ra danh sách để chọn.

Bước 1 đến 4 quan trọng nhất, vì có người báo iOS 27 đọc sót dòng và nhầm số trên iPhone thật mà máy ảo không bị.

## Tạo phím tắt

1. Mở app **Phím tắt**, tạo phím tắt mới.
2. Thêm tác vụ **Chụp ảnh màn hình** (Take Screenshot).
3. Bên dưới, thêm tác vụ **Ghi khoản chi trong ảnh** (Log payments in an image) của app. Ô ảnh phải là ảnh chụp màn hình ở bước 2.
4. Đặt tên, ví dụ "Ghi màn hình".
5. **Cài đặt > Trợ năng > Cảm ứng > Chạm vào mặt sau > Chạm hai lần**, chọn phím tắt vừa tạo.
   iPhone có nút Tác vụ thì gán phím tắt vào nút đó cũng được.

## Chưa chắc, cần thử trên máy thật

- Đọc chữ trên iOS 27 có chính xác không. App đọc mỗi ảnh hai lượt ở hai độ rộng; hai lượt ra số khác nhau thì app hỏi.
- Trên iOS 26 trở lên, phím tắt có tự mở app được khi cần chọn không. Nếu không, nó nhắc bạn mở app, và danh sách chờ sẵn 10 phút.
- "Luôn cho phép" có được nhớ mãi không.
- Màn hình của một số ngân hàng chặn chụp ảnh thì phím tắt chỉ thấy ảnh trống.
