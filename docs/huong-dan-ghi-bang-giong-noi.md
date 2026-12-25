# Ghi khoản chi bằng giọng nói và Siri

Dành cho chủ dự án và người dùng thử. **Chưa ai chạy các bước này trên iPhone thật.**
Tên menu theo iOS tiếng Việt; máy của bạn có thể ghi khác một chút.

## App làm gì

- **Nói trong app:** bấm **Ghi**, chọn **Giọng nói**, bấm micro và nói. App hiện câu nghe được và các khoản sẽ ghi, bạn xem lại rồi mới bấm **Ghi**.
- **Nói với Siri:** Siri hỏi bạn chi gì, bạn trả lời, app lưu luôn và Siri đọc lại khoản vừa ghi. Không phải mở app.
- **Spotlight và Chạm vào mặt sau:** mở thẳng màn nói, app nghe ngay.

Nói được nhiều khoản một lần: "cà phê ba mươi lăm nghìn, bún bò năm mươi nghìn". Nói được "hôm qua", "hôm kia"; "hôm qua" ở đầu câu tính cho cả câu.
Hiểu "ba mươi lăm nghìn", "ba lăm nghìn", "một triệu hai", "năm triệu rưỡi", "35k".
Câu có thể hiểu nhiều cách, ví dụ "ba hai nghìn", thì app không đoán: màn nói báo chưa rõ, Siri hỏi lại.
Tiền vào như "nhận lương mười triệu" thì app không ghi thành khoản chi; bạn nhập tay.

## Giọng nói đi đâu

- **Nói trong app:** đổi thành chữ ngay trên iPhone. Bản ghi âm không gửi đi đâu, không được giữ lại. Cần iOS 26 trở lên.
  Lần đầu iPhone tải gói tiếng Việt từ Apple, nên cần mạng một lần. Máy không nhận được tiếng Việt trên máy thì app báo và không ghi âm.
- **Nói với Siri:** Siri là của Apple, câu bạn nói có thể được Apple xử lý theo quy định của Siri. App không kiểm tra hay thay đổi được việc đó.
  App chỉ nhận phần chữ và đọc ngay trên máy.

Siri ghi được cả khi máy đang khoá, và chỉ đọc lại khoản bạn vừa nói.

## Nói với Siri

Câu gọi phải có tên app: "Hey Siri, ghi chi tiêu trong ExpenseApp". Tên này khó nói bằng tiếng Việt, nên cách chắc hơn là tự đặt tên:

1. Mở app **Phím tắt**, bấm **+**, thêm tác vụ **Ghi chi tiêu** (Log spending) của app. Để trống ô chữ.
2. Đặt tên phím tắt là **Ghi chi tiêu**.
3. Nói "Hey Siri, Ghi chi tiêu". Siri hỏi, bạn trả lời "cà phê ba mươi lăm nghìn".

## Chạm vào mặt sau iPhone

1. Trong app **Phím tắt**, tạo phím tắt có tác vụ **Nói khoản chi** của app.
2. Vào **Cài đặt > Trợ năng > Cảm ứng > Chạm vào mặt sau > Chạm ba lần**, chọn phím tắt đó.
   Chạm hai lần để dành cho phím tắt chụp màn hình nếu bạn đã gán.

## Bài thử ngắn trên iPhone

Muốn báo lỗi thì ghi lại: câu đã nói, câu app nghe được, số app hiện ra.

1. **Màn nói.** Bấm **Ghi**, chọn **Giọng nói**, cho phép micro và nhận dạng giọng nói, nói "cà phê ba mươi lăm nghìn", bấm dừng.
   Đúng khi: hiện "cà phê" và 35.000 ₫. Bấm **Ghi**, khoản đó có trong Tổng quan.
2. **Chế độ máy bay.** Bật lên rồi làm lại bước 1 với "ăn trưa một trăm hai mươi nghìn". Đúng khi: vẫn nhận được, vì không cần mạng.
3. **Hai khoản một câu:** "hôm qua bún bò năm mươi nghìn, grab ba mươi nghìn". Đúng khi: hiện hai dòng, cả hai có ngày hôm qua.
4. **Siri.** Làm phần "Nói với Siri" ở trên. Đúng khi: Siri đọc lại "cà phê 35.000 ₫" và app có khoản đó.
5. **Siri khi khoá máy.** Khoá máy rồi làm lại bước 4 với một khoản khác.
6. **Chạm vào mặt sau.** Thử cả khi app đang tắt hẳn. Đúng khi: app mở màn nói và đang nghe.

Bước 1, 2 và 4 quan trọng nhất. Xong thì xoá các khoản thử.

## Chưa chắc, cần thử trên máy thật

- iPhone nghe số tiền tiếng Việt đúng đến đâu, nhất là khi ồn.
- Siri có nhận câu gọi tiếng Việt kèm tên app không. App có thêm hai tên phụ cho Siri là "Sổ chi tiêu" và "So chi tieu".
- App cài bằng Sideloadly có hiện đủ tác vụ cho Siri và Spotlight không.
