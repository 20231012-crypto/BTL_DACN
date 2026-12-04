# Rà soát và tinh gọn DB An Tâm

Đối chiếu với mã nguồn `3760a4d`, truy vấn chỉ đọc trên schema `antam` của Supabase và cấu trúc thực tế sau khi chạy migration trên PostgreSQL thử nghiệm. DB đang phục vụ website có **45 bảng**. Bản nâng cấp giảm xuống **42 bảng PostgreSQL** và từ **44 xuống 41 bảng SQLite**.

## Bảng gộp và cách chuyển dữ liệu

| Bảng cũ | Nguyên nhân có thể gộp | Cách chuyển |
| --- | --- | --- |
| `khach_hang` | PK `id` cũng là FK tới `nguoi_dung.id`, không có dữ liệu riêng ngoài dấu hiệu đã có hồ sơ khách. | Đặt `nguoi_dung.customer_registered = 1` nếu người dùng có dòng trong bảng cũ. Mặc định `0`. Dùng cờ này khi tìm khách để tạo đơn hộ. |
| `nhan_vien` | Vòng đời theo người dùng, chỉ có một trường nghiệp vụ riêng. | Chuyển nguyên giá trị `job_title` vào `nguoi_dung.job_title`. `NULL` biểu thị chưa có chức danh. `CHECK` chấp nhận `pharmacist`, `sales`, `warehouse`. |
| `quan_tri_vien` | Chỉ có PK/FK. Quyền quản trị đã lấy từ `nguoi_dung_vai_tro`, `quyen_vai_tro` và `phan_quyen`. | Dùng vai trò `admin` hiện có. Dòng hồ sơ cũ không sinh thêm vai trò hay quyền. |

Dữ liệu tiếp tục dùng `nguoi_dung.id`, nên các khóa ngoại của đơn hàng, đơn thuốc, phiên đăng nhập, địa chỉ và nhật ký vẫn trỏ tới đúng tài khoản. `customer_registered` mô tả hồ sơ khách đã hình thành. Một khách được đổi sang vai trò nhân viên vẫn phải xuất hiện trong danh sách tạo đơn hộ như trước. Cờ này không cấp quyền. Quyền duyệt đơn thuốc tiếp tục cần chức danh dược sĩ và quyền tương ứng.

## Các cặp còn lại và lý do giữ riêng

| Cặp bảng hoặc dữ liệu | Kết quả rà soát |
| --- | --- |
| `yeu_cau_huy_hoan` và `hang_tra_ve` | Một yêu cầu có thể có tối đa một kiện trả, nhưng hai trạng thái, thời điểm xử lý và người xử lý có ý nghĩa khác nhau. `order_id` của kiện có thể suy ra từ yêu cầu. Muốn bỏ cột này hoặc gộp kiện cần đổi đồng thời API vận đơn, hàng chờ, xác nhận hoàn tiền và kiểm tra nhập kho. |
| `google_accounts` và `nguoi_dung` | Có thể ánh xạ 1–1 sang `google_subject UNIQUE`. Giữ đường liên kết danh tính riêng trong lần này để mã OAuth, quy tắc liên kết khi email trùng và tài khoản đã liên kết giữ nguyên. |
| `gio_hang` và `nguoi_dung` | Một người dùng tối đa một giỏ. Nếu bỏ bảng giỏ phải chuyển khóa ngoại `cart_id` của cả dòng thuốc lẻ và combo sang người dùng, khôi phục các bản sao cũ và đối chiếu giỏ đã lưu. |
| `chi_tiet_gio_hang` và `chi_tiet_gio_hang_combo` | Có thể thiết kế lại thành dòng giỏ có hai FK loại trừ nhau. Hiện hai loại có đường cập nhật riêng, ID có thể trùng và combo được tách thành nhiều thuốc khi giữ tồn. |
| `nha_san_xuat` và `nha_cung_cap` | Cùng có tên và trạng thái, nhưng nhà sản xuất gắn với thuốc, nhà cung cấp gắn với phiếu nhập. Tên giống nhau chưa xác định được cùng pháp nhân. |
| `don_hang`, `giao_dich_thanh_toan`, `order_status_history` | Đơn có nhiều giao dịch và nhiều sự kiện trạng thái. Tách bảng để giữ lần thử, đối soát, hoàn tiền và lịch sử giao nhận. |
| `don_thuoc` và `don_hang` | Tệp có thể được tải để nhận diện hoặc tư vấn trước khi có đơn bán. Trạng thái duyệt và quyền xem tệp có vòng đời riêng. |
| `thuoc`, `lo_thuoc`, `stock_allocations`, `lich_su_ton_kho` | Một thuốc có nhiều lô. Giữ hàng, xuất theo hạn dùng, trả hàng và kiểm kê phải quy về từng lô. |
| `cuoc_hoi_thoai`, `tin_nhan` và `yeu_cau_ho_tro` | Một phiên có nhiều tin. Tư vấn dược sĩ có trạng thái, tệp và người xử lý riêng. |
| Địa chỉ hồ sơ, `don_hang.address_json` và thông tin sản phẩm trên dòng đơn | Dữ liệu trên đơn là bản chốt lúc mua. Địa chỉ hoặc giá mới không được viết ngược vào đơn cũ. |

## Sơ đồ đã cập nhật

- [Sơ đồ lớp nghiệp vụ draw.io](diagrams/antam-class.drawio)
- [Lược đồ DB draw.io](diagrams/antam-erd.drawio), gồm năm trang. Tên bảng, kiểu dữ liệu và các khóa được lấy từ PostgreSQL đã migrate. Các hộp liệt kê khóa và cột chính. FK sang phân hệ khác có tên bảng đích ngay bên cạnh cột.

| Trang ERD | Bảng |
| --- | ---: |
| Tài khoản và phân quyền | 12 |
| Danh mục và kho | 8 |
| Giỏ hàng và đặt hàng | 11 |
| Đơn thuốc, thanh toán và đổi trả | 5 |
| Chatbot và tư vấn | 6 |

PostgreSQL có thêm `upload_intents` cho các lượt tải tệp trực tiếp lên kho riêng. SQLite lưu tệp cục bộ và không có bảng đó. MySQL trong repo là schema tham chiếu của báo cáo nguồn.

## Kiểm chứng trên môi trường riêng

- Build frontend thành công. Bộ kiểm thử SQLite đạt 42 ca, 2 ca chỉ chạy PostgreSQL được bỏ qua. PostgreSQL đạt 44/44 ca.
- Chạy bản mã cũ trên hai DB thử có dữ liệu, rồi nâng cấp. Đối chiếu từng ID, hồ sơ khách, chức danh, quyền dược sĩ và kết quả tìm khách tạo đơn hộ. Đếm lại tài khoản, vai trò, phiên, đơn, giao dịch, liên kết Google và tồn kho trước và sau.
- Phục hồi thành công bản sao lưu mã hóa tạo từ bản cũ trên cả hai DB thử. Bản sao lưu mới có phiên bản schema bên trong tệp mã hóa. Ứng dụng vẫn nhận tệp định dạng cũ và chuyển đổi ba bảng hồ sơ khi phục hồi.
- Kiểm chứng PostgreSQL từ chối nâng cấp DB cũ nếu thiếu cờ xác nhận. Khi có view phụ thuộc giả lập, migration dừng và hoàn tác cả backfill lẫn thay đổi cấu trúc, sau đó nâng cấp lại thành công khi đã xử lý phụ thuộc.
- Kiểm tra Chrome trên DB PostgreSQL thử qua hồ sơ khách, tạo đơn hộ và đăng nhập dược sĩ. Kịch bản browser smoke cũ dừng ở bước tìm nút thanh toán mô phỏng trên cả hai bản mã, vì giao diện checkout hiện đã bỏ nút đó. Các ca API thanh toán vẫn chạy trong bộ kiểm thử.

## Thứ tự áp dụng lên DB đang phục vụ website

1. Dùng DB thử trên PostgreSQL và lưu bản sao đầy đủ trước triển khai. Bản sao lưu ứng dụng dùng cho dữ liệu nghiệp vụ theo phạm vi tính năng sao lưu. Dùng bản sao lưu PostgreSQL đầy đủ cho việc quay lui cả cấu trúc, dữ liệu và lịch sử. Giữ bucket tệp riêng tư tương ứng.
2. Phối hợp cửa sổ bảo trì để dừng lượt ghi từ bản ứng dụng cũ, kể cả cập nhật thanh toán. Ghi lại bản deploy đang chạy, kiểm tra phụ thuộc ngoài mã nguồn và thời điểm phục hồi DB.
3. Chạy `npm run db:setup -- --compact-accounts` với `DATABASE_URL` đúng môi trường, hoặc dùng migration `20261204021057_compact_account_profiles.sql` qua quy trình Supabase hiện có. Thành công khi `nguoi_dung` có hai cột mới, ba bảng hồ sơ không còn, và các vai trò, quyền cùng FK còn đủ. Migration có giao dịch nguyên tử và không dùng `CASCADE`.
4. Chuyển lưu lượng sang bản mới. Kiểm tra đăng nhập, mời nhân viên, tạo đơn hộ, duyệt đơn thuốc, thanh toán và hàng trả về trước khi mở ghi bình thường. Nếu cần quay lui trước khi mở ghi, phục hồi DB cùng bản ứng dụng trước nâng cấp. Khi đã có giao dịch mới, đối soát và bảo toàn giao dịch phát sinh trước khi phục hồi DB.

Migration gộp hồ sơ **đã kiểm thử, chưa áp dụng lên Supabase đang phục vụ website**. Bước tự chạy migration khi Vercel khởi động không xóa ba bảng hồ sơ.
