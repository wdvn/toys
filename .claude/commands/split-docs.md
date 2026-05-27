---
description: Chia nhỏ một file tài liệu lớn thành nhiều file Markdown trong thư mục docs/, sau đó viết lại file gốc thành trang index ngắn gọn.
allowed-tools: Read, Write, Edit, Bash(find:*), Bash(ls:*), Bash(mkdir:*), Bash(wc:*)
---

Nhiệm vụ của bạn là chia nhỏ file tài liệu lớn thành các file Markdown riêng biệt, có cấu trúc rõ ràng, dễ điều hướng.

## Đầu vào

File cần chia: $ARGUMENTS

Nếu `$ARGUMENTS` trống, mặc định dùng `README.md` trong thư mục hiện tại.

---

## Quy trình thực hiện

### Bước 1 — Đọc và phân tích file nguồn

Đọc toàn bộ nội dung file. Xác định:
- Danh sách tất cả heading cấp `##` (H2) — đây là ranh giới chia file
- Số lượng section và tên từng section
- Tổng số dòng và kích thước file

Nếu file có ít hơn 3 section H2 hoặc dưới 100 dòng, thông báo cho người dùng rằng file quá nhỏ để cần chia và dừng lại.

### Bước 2 — Lập kế hoạch chia file

Từ danh sách H2 sections, xây dựng mapping:

- Mỗi section H2 (và toàn bộ nội dung bên dưới nó đến H2 tiếp theo) → 1 file riêng
- Đặt tên file: `NN-slug.md` với `NN` là số thứ tự 2 chữ số (01, 02, ...) và `slug` là tên section viết thường, bỏ dấu tiếng Việt, thay dấu cách bằng gạch ngang
  - Ví dụ: "Tổng quan" → `01-tong-quan.md`
  - Ví dụ: "Xử lý sự cố" → `10-xu-ly-su-co.md`
  - Ví dụ: "Private Registry" → `09-private-registry.md`
- Nếu nhiều section liên quan chặt (ví dụ: "Kiến trúc" và "Tổng quan"), có thể gộp vào 1 file — hãy dùng nhận định để quyết định

Trình bày kế hoạch (tên file → tên section) rõ ràng trước khi thực hiện. Đây là bước quan trọng để người dùng review.

### Bước 3 — Chuẩn bị thư mục docs

Xác định thư mục `docs/` cạnh file nguồn:
- Nếu file nguồn là `README.md` → `docs/` cạnh `README.md`
- Nếu file nguồn là `some/path/guide.md` → `some/path/docs/`

Dùng Bash để tạo thư mục nếu chưa tồn tại:
```bash
mkdir -p <đường-dẫn-docs>
```

### Bước 4 — Tạo từng file trong docs/

Với mỗi file trong kế hoạch:

1. **Nội dung chính**: Copy toàn bộ phần nội dung của section đó từ file nguồn, giữ nguyên heading, code block, bảng, list
2. **Tiêu đề file**: Dùng tên section H2 làm H1 (`#`) ở đầu file — bỏ số thứ tự nếu section gốc có đánh số
3. **Navigation footer**: Thêm dòng navigation ở cuối mỗi file theo format:

   ```markdown
   ---
   
   **← [Tên section trước](tên-file-trước.md)** | **[Tên section sau →](tên-file-sau.md)**
   ```
   
   - File đầu tiên: chỉ có "Tiếp theo →"
   - File cuối cùng: chỉ có "← Trước đó"
   - Các file giữa: có cả hai

4. Viết file bằng Write tool

### Bước 5 — Viết lại file gốc thành trang index

Thay thế toàn bộ nội dung file gốc bằng một trang index bao gồm:

1. **Tiêu đề gốc** (H1) và mô tả ngắn (blockquote hoặc đoạn đầu tiên của file gốc — giữ nguyên)
2. **Bảng tài liệu** — liệt kê tất cả file đã tạo:

   ```markdown
   ## Tài liệu
   
   | # | Tài liệu | Nội dung tóm tắt |
   |---|---|---|
   | 01 | [Tên section](docs/01-slug.md) | 1 dòng mô tả nội dung |
   | 02 | [Tên section](docs/02-slug.md) | 1 dòng mô tả nội dung |
   ```
   
   Mô tả 1 dòng: tóm tắt từ heading con (H3) đầu tiên hoặc đoạn đầu của section đó

3. **Quick start** (nếu file gốc có section "Cài đặt nhanh" hoặc tương đương): giữ lại tóm tắt 10–15 dòng quan trọng nhất với link "Xem đầy đủ →"
4. Không thêm nội dung mới — chỉ distill từ file gốc

### Bước 6 — Báo cáo kết quả

In tóm tắt:
- Số file đã tạo
- Thư mục docs/
- Kích thước file gốc trước và sau
- Danh sách file với số dòng

---

## Quy tắc bắt buộc

- **Không mất nội dung**: mọi chữ trong file gốc phải xuất hiện ở ít nhất 1 file trong docs/ hoặc file index. Kiểm tra bằng cách đảm bảo tổng nội dung được copy ra đủ
- **Không thêm nội dung mới**: chỉ tổ chức lại, không viết thêm giải thích mới vào docs/
- **Link tương đối**: tất cả link trong navigation và index phải là đường dẫn tương đối (không dùng absolute path)
- **Giữ nguyên code block**: không chỉnh sửa code trong backtick, kể cả indent
- **Idempotent**: nếu thư mục docs/ đã tồn tại với các file cùng tên, hỏi người dùng trước khi ghi đè — trừ khi người dùng đã chỉ định rõ
