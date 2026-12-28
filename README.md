# Noti MiBand 10 (iOS)

Ứng dụng iOS cảnh báo **sắp mất kết nối / chống quên iPhone** cho **Xiaomi Smart Band 10 (Quốc tế)** bằng cách đo cường độ sóng BLE (`RSSI`) song song với **Mi Fitness**, sau đó bắn Local Notification để iOS tự đẩy sang vòng qua **ANCS** (hiển thị thông báo + rung ngay trên cổ tay trước khi sóng đứt hẳn).

Dự án được thiết kế sẵn theo đúng bảng GATT thực tế của **Xiaomi Smart Band 10**:
- Service nhận diện: `FDAB`, `FE95`, `180F` (Pin `2A19`), `180D` (Nhịp tim `2A37`).
- Đã xác nhận Band 10 **không có** `1803` (Link Loss) hay `1802` (Immediate Alert), nên cảnh báo phải kích hoạt sớm trước khi đứt sóng.

---

## 1. Hai chế độ hoạt động trong app

1. **24/7 Tiết kiệm Band (Khuyên dùng hằng ngày)**
   - Không cần bật *Chia sẻ nhịp tim* trên Mi Band 10 → giữ nguyên thời lượng pin vòng đeo.
   - Dùng `CLLocationManager` ở mức chính xác rất thấp (`3 km`) để giữ app không bị iOS đóng băng khi tắt màn hình, định kỳ đọc `RSSI` (mặc định mỗi `3s`).
   - Cần cấp quyền Vị trí: **Luôn cho phép (Always)**.

2. **Nhịp tim 180D (Chuẩn iOS — không cần Vị trí)**
   - Bật thủ công tính năng **Chia sẻ nhịp tim** trên Mi Band 10 khi đi cà phê / nơi đông người.
   - Gói thông báo `2A37` từ vòng sẽ tự đánh thức app theo chuẩn `bluetooth-central` để đo `RSSI`.
   - Đánh đổi: Mi Band 10 sẽ tốn pin hơn nhiều khi bật liên tục.

> **Cơ chế chống báo giả:** App lọc trung bình trượt theo số mẫu liên tiếp (mặc định `3` mẫu) và chỉ báo lại sau khoảng chờ (`45s`), tự nạp lại trạng thái ngay khi sóng mạnh trở lại (`ngưỡng + 6 dBm`).

---

## 2. Đẩy code lên GitHub để tự build `.ipa` (từ Windows)

1. Tạo một repository mới (trống, không tick README) trên GitHub, ví dụ: `noti-miband-10`.
2. Mở **PowerShell** tại thư mục dự án (`c:\Users\Ten La Gi\Desktop\Noti Miband 10`) và chạy:

```powershell
git init
git add .
git commit -m "Initial NotiMiband10 iOS app and GitHub Actions IPA workflow"
git branch -M main
git remote add origin https://github.com/<TEN_TAI_KHOAN>/noti-miband-10.git
git push -u origin main
```

3. Trên GitHub, mở tab **Actions** → chọn workflow **Build Unsigned IPA** đang chạy (mất khoảng 2–4 phút).
4. Khi chạy xong (dấu tích xanh), cuộn xuống mục **Artifacts** và tải file **`NotiMiband10-unsigned-ipa`** (giải nén sẽ được `NotiMiband10-unsigned.ipa`).

*(Bạn cũng có thể bấm nút **Run workflow** trong tab Actions bất cứ lúc nào để build lại.)*

---

## 3. Cài file `.ipa` lên iPhone từ Windows

Chọn 1 trong 2 công cụ phổ biến (dùng Apple ID miễn phí):

- **Sideloadly (đơn giản nhất):**
  1. Cài Sideloadly trên Windows (và iTunes/iCloud bản non-Store nếu máy chưa có).
  2. Cắm iPhone bằng cáp USB, mở Sideloadly, kéo thả `NotiMiband10-unsigned.ipa` vào.
  3. Nhập Apple ID → bấm **Start**.
  4. Trên iPhone: **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → Tin cậy email Apple ID của bạn.
  5. *(Tài khoản miễn phí cần ký lại mỗi 7 ngày qua Sideloadly).*

- **SideStore (tiện lâu dài):**
  - Sau khi cài lần đầu qua máy tính, SideStore cho phép gia hạn tự động qua Wi-Fi ngay trên iPhone, không cần cắm lại Windows mỗi tuần.

*(Lưu ý: Khi dùng Apple ID miễn phí, nếu lỗi trùng Bundle ID hãy đổi `PRODUCT_BUNDLE_IDENTIFIER` trong `project.yml` sang chuỗi duy nhất của bạn, ví dụ `com.tenban.notimiband10`, rồi push lại để build.)*

---

## 4. Cài đặt bắt buộc trên iPhone & Mi Fitness

1. **Cấp quyền trong app `Noti MiBand 10`:**
   - **Bluetooth:** Cho phép.
   - **Thông báo:** Cho phép.
   - **Vị trí (nếu dùng chế độ 24/7):** Cài đặt iPhone → `Noti MiBand 10` → Vị trí → **Luôn luôn**.
2. **Bật đẩy thông báo trên Mi Fitness:**
   - Mở **Mi Fitness → Thiết bị → Thông báo ứng dụng**.
   - Bật thông báo cho **Noti MiBand 10** (nếu không thấy tên riêng, hãy bật mục **Khác / Other**).
3. **Thử rung thực tế (bắt buộc khóa màn hình):**
   - Trong app, bấm **"Test sau 5s (khóa màn hình)"** rồi **bấm nút nguồn tắt màn hình iPhone ngay**.
   - Vì giao thức **ANCS** của iOS mặc định chỉ đẩy thông báo sang Mi Band 10 khi màn hình iPhone đang khóa.
4. **Cân chỉnh ngưỡng RSSI thực tế:**
   - Bỏ iPhone trên bàn, cầm cổ tay đeo Mi Band 10 đi ra khoảng cách bạn muốn được nhắc (thường 5–8 m).
   - Bấm **"Lấy sóng hiện tại làm ngưỡng"** (hoặc chỉnh thanh trượt khoảng `-78` đến `-86 dBm`).
   - Bật **"Bật theo dõi chống quên"**.
