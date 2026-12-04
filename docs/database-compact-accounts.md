# Tinh gọn dữ liệu An Tâm

Thiết kế PostgreSQL trong schema `antam` giảm từ **45 xuống 39 bảng vật lý**. SQLite giảm từ **44 xuống 41 bảng**, với mô hình lưu giỏ và hàng trả đơn giản hơn cho chế độ cục bộ. Các ID nghiệp vụ và đường dẫn API giữ nguyên.

| Bảng nguồn | Bảng lưu sau khi gộp trên Supabase | Dữ liệu giữ lại |
| --- | --- | --- |
| `khach_hang` | `nguoi_dung` | `customer_registered` giữ dấu hiệu hồ sơ khách, kể cả sau khi đổi vai trò. |
| `nhan_vien` | `nguoi_dung` | `job_title` giữ chức danh gốc. Điều kiện duyệt đơn vẫn cần chức danh dược sĩ và quyền duyệt. |
| `quan_tri_vien` | `nguoi_dung_vai_tro` | Dùng vai trò `admin` hiện có. Bảng hồ sơ admin cũ chỉ gồm ID. |
| `google_accounts` | `nguoi_dung` | `google_subject` duy nhất khi có giá trị. Định danh Google giữ nguyên theo ID người dùng. |
| `gio_hang` | `nguoi_dung` | `cart_id` giữ nguyên ID giỏ, `cart_updated_at` giữ thời điểm cũ. Cả dòng thuốc và dòng combo trỏ đến `nguoi_dung.cart_id`. |
| `hang_tra_ve` | `yeu_cau_don_hang` | Gộp với yêu cầu hủy/hoàn cũ. Giữ `return_id`, trạng thái, vận đơn, ghi chú, nhân viên và thời điểm nhận/kiểm. `order_id` lấy từ chính yêu cầu. |

Ứng dụng vẫn có thể đọc và ghi qua tên cũ dưới dạng view. Các view nằm trong schema riêng `antam`, dùng quyền của bên gọi và cho phép bản Vercel cũ tiếp tục hoạt động trong lúc cập nhật. View `yeu_cau_huy_hoan` giữ bố cục cũ của yêu cầu, vì vậy các trường nội bộ của kiện trả được phục vụ qua các luồng có quyền tương ứng.

Giỏ thuốc và giỏ combo có thể có ID dòng trùng nhau và được cập nhật qua hai đường dẫn khác nhau. Giữ lớp chi tiết để tránh đổi ID và công thức giữ tồn. Đơn hàng tiếp tục tách giao dịch, lịch sử, phân bổ tồn và đơn thuốc vì các mô hình này có vòng đời riêng hoặc quan hệ một-nhiều. Địa chỉ và giá chốt trên đơn được giữ để hồ sơ và danh mục cập nhật mà không sửa đơn lịch sử.

## Sơ đồ và tài liệu

- [Sơ đồ lớp nghiệp vụ draw.io](diagrams/antam-class.drawio)
- [Sơ đồ PostgreSQL draw.io](diagrams/antam-erd.drawio) gồm năm trang, trích từ schema đã nâng cấp. FK trỏ sang phân hệ khác ghi tên bảng đích ngay trong hộp.

| Trang ERD | Số bảng vật lý |
| --- | ---: |
| Tài khoản và phân quyền | 11 |
| Danh mục và kho | 8 |
| Giỏ hàng và đặt hàng | 10 |
| Đơn thuốc, thanh toán và đổi trả | 4 |
| Chatbot và tư vấn | 6 |

## Kiểm tra và vận hành

- Tạo bản sao lưu PostgreSQL đầy đủ schema `antam` và phục hồi lên DB loopback. Chạy thử đúng bốn migration trên bản phục hồi, so sánh dữ liệu từng dòng các bảng liên quan trước và sau, gồm giỏ thuốc lẻ, combo và hàng trả về.
- Kiểm tra quyền, đăng ký, đơn hàng, thanh toán, FEFO, đổi trả, chatbot, báo cáo và sao lưu qua bộ test PostgreSQL. Bộ test SQLite chạy theo cấu trúc tương ứng. Bản ứng dụng cũ cũng được kiểm tra riêng trên các view tương thích.
- Bản sao lưu ứng dụng phiên bản schema 3 lưu cả hàng trả về và hỗ trợ các bản cũ. Nếu bản cũ thiếu dữ liệu hàng trả về mà DB đang có kiện trả, quá trình phục hồi dừng để bảo toàn dữ liệu. Tệp đính kèm riêng vẫn nằm trong kho lưu trữ tương ứng.
- Khi triển khai lại ở môi trường khác, sao lưu trước và áp dụng bốn migration gộp theo thứ tự. `npm run db:setup -- --compact-accounts` là đường nâng cấp có chủ đích. Dùng một giao dịch có khóa ghi và kiểm tra đối chiếu dữ liệu trước `COMMIT`. Tác vụ tự bổ sung schema khi Vercel khởi động không chạy các bước gộp.
- Nếu cần quay lại bản Vercel cũ, các view giữ được đường truy cập nghiệp vụ trên schema mới. Giữ bản sao lưu gốc để phục hồi toàn bộ schema nếu cần. Trước khi phục hồi sau khi đã có giao dịch mới, phải bảo toàn dữ liệu phát sinh kể từ lúc sao lưu.
