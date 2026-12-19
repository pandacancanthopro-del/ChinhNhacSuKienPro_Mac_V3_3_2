# Chỉnh Nhạc Sự Kiện Pro macOS 3.3.2 — Single Screen

Nâng cấp từ mã nguồn YouTube MultiScreen Pro 2.7.1 Universal Legacy đã build thành công. Mục tiêu: macOS 11.0+ (Intel x86_64 và Apple Silicon arm64). Giữ nguyên tên bundle/file cài đặt ứng dụng trong Applications, mã máy, public key, thư mục KEY, ID gói và các thiết lập danh sách cũ để nâng cấp không tạo app song song.

## V3.3.2 — Phát và điều khiển khi chỉ có một màn hình
- Chọn màn hình đang dùng trên Mac và bấm BẬT LED OUT hoặc chọn video: nếu chỉ có một màn hình, hoặc màn phát trùng màn của cửa sổ điều khiển, thanh điều khiển tự xuất hiện ở đáy. Không cần xác nhận thêm vì vẫn có nút tắt và quay lại. Cửa sổ sử dụng vùng làm việc khả dụng để không bị Dock/menu bar macOS che.
- Thanh điều khiển native: dán link YouTube, phát link, thêm hàng chờ, chọn MP3/MP4/file hỗ trợ; chọn bài hàng chờ và 10 ô phát nhanh; Phát/Tạm dừng/Dừng/Bài tiếp/±10 giây; trạng thái, thời gian, tua, âm lượng, MC, mute, Fade, chọn và dừng FX, âm lượng FX. Tất cả dùng chung trình phát, queue và âm lượng từ V3.3.1; không tạo trình phát âm thanh phụ.
- Nhập tên bài và bấm Tìm YouTube: mở trình duyệt sẵn có tại bảng điều khiển chính, giữ nguyên trình phát LED. Sau khi chọn video, nhấn PHÁT ĐANG XEM để trở lại màn phát. Nút Bảng điều khiển và MÀN PHÁT (hoặc Cài đặt → Hiện màn phát / LED OUT) chuyển qua lại mà không chủ động dừng hoặc tải lại bài. Auto-next/điện thoại không tự giành cửa sổ đang tìm bài.
- Thu gọn: chỉ để lại dải mỏng có nút Hiện điều khiển, Bảng điều khiển và Tắt LED. Tùy chọn Tự thu gọn (mặc định tắt) thu gọn sau 6 giây khi video đang phát, con trỏ ngoài thanh và không nhập liệu/kéo thanh/mở menu. ESC hoặc Tắt LED vẫn đóng trình chiếu.
- Chọn một màn hình ngoài độc lập (chế độ mở rộng màn hình macOS): không hiển thị thanh điều khiển, video lấp đầy màn chiếu. Nếu màn ngoài mất kết nối, V3.3.2 giữ cơ chế an toàn tạm dừng và ẩn; hãy chọn màn chính, áp dụng và bấm Phát để tiếp tục. Chế độ mirror/phản chiếu không thể tách nội dung trên hai màn vật lý.
- Hàng chờ, âm lượng, FX, KEY, QR, bố cục và khóa điện thoại giữ nguyên. Hàng chờ/ô nhanh chọn bằng ID bài ổn định; thao tác tua bằng kéo được kiểm tra phiên phát hiện tại để giảm lỗi khi Remote đổi bài.

### Kiểm tra trên máy Mac thật
1. Tháo HDMI trước khi mở ứng dụng; bật LED OUT. Xác nhận thanh điều khiển ở đáy không bị Dock macOS che. Dán link, phát video, chọn MP4/MP3, tua, thay âm lượng và thử FX.
2. Thu gọn/hiện lại, bật tự thu gọn, rê chuột vào thanh, mở dropdown và nhập tên; xác nhận luôn có nút Hiện điều khiển, chuột/nhập liệu không bị mất ngoài ý muốn. Bấm Bảng điều khiển, MÀN PHÁT, tìm YouTube và PHÁT ĐANG XEM: kiểm tra nhạc tiếp tục khi chỉ chuyển cửa sổ.
3. Thử chọn bài chờ, ô nhanh, thay đổi queue/âm lượng trên điện thoại trong khi dock mở, phát chồng hiệu ứng và dừng FX. Kiểm tra V3.3.1 phục hồi mức nhạc.
4. Kết nối màn hình ngoài ở chế độ mở rộng, chọn màn LED riêng và kiểm tra không có dock. Thử ngắt/cắm HDMI, đổi sang màn hình đang dùng, xác nhận không tự phát sau khi màn ngắt.
5. Đã chạy test web mô phỏng và kiểm tra tĩnh các đường gọi của dock. Self-test Swift về chế độ màn hình/chiều cao dải điều khiển được thêm vào workflow. Chưa chạy biên dịch AppKit và kiểm tra bố cục/tương tác trên máy Mac thật.

## V3.3.1 — Sửa âm lượng sau khi phát hiệu ứng
- Mức nhạc chính và mức FX độc lập. Mặc định FX không giảm nhạc. Khi dừng thủ công, kết thúc tự nhiên, lỗi giải mã hoặc mất callback, ứng dụng giải phóng trạng thái FX và áp dụng lại âm lượng nhạc hiện hành. Áp dụng lại lần nữa sau 0,35 giây nếu vẫn cùng lần phát và không có FX mới.
- Cài đặt → Thiết lập sự kiện / màn hình chờ → **Tạm giảm nhạc 50% khi phát hiệu ứng**: tùy chọn mặc định tắt, cho phép giảm nhạc trong lúc có FX. Nếu nhiều FX đang phát, chỉ khôi phục sau khi FX cuối cùng kết thúc hoặc bấm Dừng tất cả. FX không tự thay đổi mức âm lượng đã đặt, MC, Fade hoặc tắt tiếng. Nếu đã bật MC hoặc Fade trước đó thì trạng thái đó vẫn được giữ. Nếu chỉnh âm lượng chính trong khi FX phát, giữ giá trị mới.
- Cả Mac và Web Remote gọi cùng một cơ chế. Remote hiển thị số FX đang phát và trạng thái giảm nhạc tạm thời, không gửi lệnh chỉnh âm lượng nhạc khi phát hoặc dừng FX. Đóng/mở lại trang điện thoại sau cập nhật.
- Không thay đổi ID ứng dụng, KEY, hàng chờ, ghép đôi, cấu hình bố cục và khóa thanh trượt.

### Kiểm thử lỗi âm lượng
1. Phát YouTube, sau đó MP4; đặt nhạc 70%, FX 50%; phát/dừng FX từ điện thoại và Mac. Sau khi FX hết tiếng, nhạc phải trở lại đúng 70%; mặc định không hạ nhạc trong lúc FX phát.
2. Bật tùy chọn giảm nhạc 50%: 70% → 35% → 70%. Phát hai FX cùng lúc, chờ FX đầu kết thúc (vẫn giảm), chờ FX cuối hoặc dừng tất cả (khôi phục). Thử bấm nhanh phát/dừng/phát, file hiệu ứng hỏng hoặc thiếu.
3. Chỉnh nhạc thành 60% trong khi FX đang phát: sau khi FX dừng phải là 60%, không phải mức cũ/100%. Thử đang tắt tiếng, MC, Fade Out, đổi bài và đổi nguồn. Không tự bật tiếng hay hủy MC/Fade. 
4. Kiểm thử Node mô phỏng Remote và trình phát đã đạt, bao gồm hiển thị mức FX, tự động giảm/khôi phục, phát chồng và không gửi lệnh nhạc ngoài ý muốn. Kiểm thử mô hình Swift chạy trong workflow sau khi biên dịch. Chưa chạy native AVAudioPlayer/WebKit trên Mac hoặc đo mức âm thanh thực tế; nếu lỗi đến từ thiết bị âm thanh/macOS khác, cần kiểm tra thêm trên máy thật.

## V3.3 — Ưu tiên ổn định khi chạy sự kiện
- Trạng thái phát theo trình phát thực tế: đang tải, chờ dữ liệu, đang phát, tạm dừng, đã dừng, hết bài và lỗi. Bài chọn từ danh sách chỉ bị lấy khỏi hàng chờ sau khi trình phát báo đang phát. Có thời gian chờ, thông báo lỗi và lệnh thử lại. Bài lỗi chưa phát thành công còn trong hàng chờ; nút bài tiếp bỏ qua bài lỗi đã ghi nhận. Chọn lại bài thủ công để thử lại.
- Mỗi lần phát có UUID riêng, bỏ qua thông báo cũ; từng bài hàng chờ có UUID ổn định (tự chuyển dữ liệu cũ). Tự phát bài kế tiếp có thể bật/tắt trong Cài đặt. Nếu không thể phát YouTube, chọn **Nhạc offline dự phòng** trên Mac hoặc điện thoại để phát file local đã gán trong hàng chờ/ô nhanh. Không tải nhạc YouTube xuống máy.
- Mức âm lượng chính, Fade, MC giảm nhạc và tắt tiếng được tách riêng; giữ âm lượng/tắt tiếng qua lần chuyển bài. Fade/MIX MƯỢT tăng lại âm sau khi bài mới báo đang phát. Chuyển mượt tuần tự, không phải crossfade hai deck.
- HDMI/LED: tự cập nhật danh sách màn hình khi macOS báo thay đổi; nếu màn chiếu đang dùng bị ngắt, tạm dừng/ẩn nội dung thay vì tự chuyển sang màn điều khiển. Khi cắm lại hoặc chọn màn khác, nhấn Phát để tiếp tục. ESC đóng LED. Có chống ngủ khi LED mở, chữ chờ tùy chỉnh, và lựa chọn giữ tỷ lệ/lấp đầy video offline.
- Lưu phiên định kỳ 10 giây và khi có thay đổi chính; khôi phục bài/vị trí theo xác nhận người dùng, không tự phát sau khi mở lại. Cài đặt → xuất/nhập phiên (JSON) gồm hàng chờ, ô nhanh, âm lượng, bố cục, đường dẫn hiệu ứng, bài/vị trí. Xuất chỉ chứa tham chiếu file, không chép nhạc/video vật lý; không chứa KEY/PIN/token QR. Khi nhập phải tắt LED; lưu bản dự phòng trước khi ghi đè. Lịch sử tối đa 100 bài và nhật ký lỗi xoay vòng.
- Ba chế độ bố cục: karaoke, sự kiện, máy yếu; tiếp tục hỗ trợ ẩn/hiện từng nhóm/nút, mặc định giữ lựa chọn cũ. Cache ảnh thu nhỏ giới hạn; giảm tải khi hàng chờ dài.
- Remote: trạng thái phát, lỗi và thử lại, 10 ô nhanh, lên/xuống hàng chờ, Fade/MC, auto-next, nhạc offline; 30 bài/trang, lấy lại danh sách chỉ khi có thay đổi. Vẫn có QR/PIN lưu ghép đôi và khóa riêng 3 slider; giao diện Remote hỗ trợ tối đa 1000 bài, danh sách cũ vượt số đó vẫn giữ trên Mac.
- Tất cả tên bundle/ID ứng dụng và pkg, dữ liệu KEY, các thiết lập cũ quan trọng tiếp tục giữ nguyên. Không gỡ bản cũ trước khi cập nhật; nên sao lưu và đóng app cũ.

## V3.2 — Tùy chỉnh giao diện, QR và khóa chống chạm nhầm
- Mac: nhấn **⚙ GIAO DIỆN** (góc dưới) hoặc Cài đặt → Tùy chỉnh giao diện. Tích/bỏ tích từng nút, từng nhóm (nguồn, tìm kiếm, transport, âm lượng, FX, thời gian, danh sách chờ, 10 ô nhanh). Các nút cùng hàng tự chia lại; hàng trống được ẩn. Thay đổi chỉ tác động giao diện, không xóa nội dung, không ngừng phát và không vô hiệu lệnh điện thoại.
- Nhấn **HIỆN TẤT CẢ** để phục hồi. **KHÓA CẤU HÌNH** ngăn sửa bố cục, gán ô nhanh và thay hiệu ứng; nhấn lại để mở khóa. Lưu lựa chọn ẩn/hiện và trạng thái khóa theo tài khoản macOS. Nút GIAO DIỆN và khóa cấu hình luôn có đường truy cập; không thể tự ẩn chúng.
- Khi bấm **📱 QR ĐIỆN THOẠI** hoặc Công cụ → QR kết nối điện thoại, app mở bảng kết nối và khởi động LAN Remote trên IP đã lưu hợp lệ hoặc IP nội bộ đầu tiên. Chờ máy chủ báo sẵn sàng, QR nền trắng sẽ hiện lớn cùng PIN. Quét bằng camera iPhone/Android. Nếu muốn dùng IP khác, nhấn TẮT / ĐỔI IP, chọn IP mới và bật kết nối. Nếu không có IP, kết nối cùng Wi-Fi rồi bấm làm mới mạng. Nếu QR lỗi, mở địa chỉ hiển thị và nhập PIN; nút Sao chép link ghép đôi vẫn dùng khi máy chủ sẵn sàng.
- QR dùng Core Image với vùng trắng 4 module, không dùng NSRectFill. QR chứa token ghép đôi; giữ kín mã, không đưa lên màn LED hoặc mạng công cộng. Không tự mở Remote khi khởi động trừ khi bật tùy chọn cũ.
- Điện thoại: ba thanh thời gian, âm lượng nhạc và âm lượng FX **mặc định khóa**. Nhấn ổ khóa cạnh mỗi thanh để cho phép kéo hoặc khóa lại. Nút Mở/Khóa cả 3 cho thao tác nhanh. Tất cả số liệu vẫn đồng bộ từ Mac; các nút phát/dừng/±10 giây/tắt tiếng vẫn dùng được. Khi khóa, trình duyệt vô hiệu hóa input và chặn lệnh sửa giá trị; khóa lại giữa thao tác sẽ hủy thao tác chưa gửi.
- Trạng thái khóa lưu riêng trong trình duyệt trên từng điện thoại; không thay đổi máy Mac hay thiết bị khác. Nếu xóa dữ liệu web, cả ba thanh trở về trạng thái khóa. Đây là khóa chống chạm nhầm giao diện, không phải cơ chế hạn chế quyền API của Remote.
- Một lần phát có ID riêng; tua bài yêu cầu ID khớp với bài đang phát để giảm rủi ro gửi lệnh cũ sang bài mới. Hãy tải lại trang Remote sau khi nâng cấp nếu điện thoại còn mở bản cũ.
- Dữ liệu KEY, danh sách chờ, hiệu ứng, 10 ô phát nhanh, preview, app ID và đường dẫn ứng dụng giữ nguyên. Lựa chọn ẩn/hiện dùng khóa lưu mới, mặc định hiện đủ.

## Giữ nguyên V3.1 — Giao diện Windows
- Làm lại giao diện AppKit nền sáng, nút viền màu theo nhóm; menu tiếng Việt, chọn màn hình, nút LED OUT bật/tắt, điều khiển phát và thanh thời gian.
- Trình duyệt YouTube bên trái, danh sách chờ có hình thu nhỏ và 10 ô phát nhanh bên phải. Ô nhanh gán file/link, đổi tên, xóa, nhấp đúp để phát hoặc kéo file vào ô; lưu qua lần khởi động sau.
- 16 ô hiệu ứng sân khấu cố định. Có 5 âm thanh mặc định đi kèm; 11 ô còn lại nhấn để gán MP3/WAV riêng. Nhấp phải để đổi file. Âm thanh gán cho ô được sao chép vào Application Support. Hiệu ứng thêm ngoài 16 ô chọn trong danh sách.
- Đánh dấu vị trí bài đang phát và nhảy đến mốc đã lưu; MIX MƯỢT giảm âm rồi chuyển bài và tăng âm trở lại, **không phải crossfade đồng thời hai deck**.
- Mặc định ẩn preview phụ để giống giao diện Windows và giảm tải; bật lại bằng menu Cài đặt hoặc chọn Video/Ảnh nhẹ. Khóa cấu hình ngăn gán/xóa ô nhanh và chỉnh hiệu ứng; không khóa các nút phát.
- Sửa lỗi Swift NSRectFill trong tạo QR bằng NSBezierPath(rect: rect).fill().
- Giữ KEY offline, ID app/pkg, dữ liệu hàng chờ, phiên bản tối thiểu macOS 11.0 và hỗ trợ 2 kiến trúc như cũ.

## Các tính năng giữ lại từ V3.0
- Web Remote Android/iPhone chạy cùng Wi-Fi: quét QR, PIN 6 số, mã ghép đôi lưu lại. Cổng 8765, chỉ chọn IPv4 Wi-Fi/Ethernet nội bộ; mặc định tắt. Có thể tự bật khi khởi động, sao chép link riêng, đổi PIN/QR và tắt server.
- Điện thoại điều khiển phát, tạm dừng, dừng, tua, bài tiếp, âm lượng, FX, thêm link YouTube, xem và xóa/phát bài trong danh sách chờ; tìm theo tên bài trên trình duyệt Mac hoặc mở YouTube trên điện thoại. Có hướng dẫn thêm icon màn hình chính. Không gửi video/âm thanh từ điện thoại; Mac vẫn là máy phát.
- Danh sách YouTube chống trùng theo ID video, chọn phát từ danh sách sẽ lấy bài khỏi hàng chờ khi trình phát xác nhận đang phát; lưu và khôi phục danh sách. Remote kiểm tra ID bài để tránh thao tác sai hàng khi danh sách thay đổi.
- Tùy chọn xem trước Video, Ảnh nhẹ (ảnh tĩnh), Ẩn; điều chỉnh chiều cao, lưu lựa chọn. Chế độ nhẹ/ẩn không tải trình phát thứ hai và không thay đổi màn hình TV. Video preview vẫn là trình phát YouTube tắt tiếng riêng, không phải mirror chính xác.
- Chia các nút hàng chờ thành nhiều hàng, rút ngắn nhãn, thêm nút phát bài tiếp. Icon Mac và web từ tài nguyên ứng dụng bạn cung cấp.
- Dọn trình phát/observer khi chuyển MP4/YouTube và khi tắt TV; kiểm tra định dạng microphone trước khi cài audio tap.
- Giữ các chức năng phát YouTube theo giới hạn nhúng của YouTube, TV/LED OUT, MP4, hiệu ứng, Fade, MC, kiểm tra trước sự kiện, giọng nói, KEY offline.

## Cách build như lần 2.7.1 bằng GitHub (Windows)
1. Sao lưu bản cũ. Tạo repository **Private** riêng, ví dụ ChinhNhacSuKienPro-Mac-3.3.2. Để main làm nhánh mặc định. Không đưa khóa riêng tạo KEY lên GitHub.
2. Giải nén ZIP này. Tải các file ở gốc và kéo thả **cả bốn thư mục Sources, Effects, Resources, Tests** vào trang Upload files. Nếu dùng Choose files thì chỉ chọn file, không chọn thư mục. Dùng kéo thả để giữ đường dẫn. Commit.
3. Nếu thư mục .github không được GitHub nhận: chọn Add file → Create new file, đặt tên **.github/workflows/build-macos-pkg.yml**. Mở WORKFLOW_COPY_3_3_2.txt bằng Notepad, copy toàn bộ rồi dán vào ô nội dung trên GitHub. Commit trực tiếp vào main. Nếu .github đã được tải đầy đủ thì bỏ qua bước này.
4. Vào Actions → Build Chinh Nhac Su Kien macOS 3.3.2 Single Screen Universal PKG. Workflow tự chạy khi commit hoặc nhấn Run workflow. Chờ dấu tích xanh; kiểm tra các bước parse, web validation, compile Universal, headless self-test và đóng gói.
5. Mở run thành công, tải artifact ChinhNhacSuKienPro-Mac-3-3-2-SingleScreen-PKG; giải nén lấy **ChinhNhacSuKienPro_Mac_3_3_2_SingleScreen.pkg**.
6. Sao lưu dữ liệu và thoát app cũ trước khi cài. App vẫn nằm trong Finder → Applications → YouTube MultiScreen Pro. Tiêu đề ứng dụng mới là Chỉnh Nhạc Sự Kiện Pro macOS 3.3.2. KEY hợp lệ đã cấp vẫn dùng được trên chính máy có UUID cũ. Không xóa thư mục Application Support.

## Dùng điện thoại
1. Mac và điện thoại cùng Wi-Fi/Ethernet nội bộ tin cậy; bật Remote bằng nút ĐIỆN THOẠI trên Mac.
2. Chọn IP, bật kết nối. Sau khi báo sẵn sàng, quét QR bằng Camera hoặc mở địa chỉ IP:cổng rồi nhập PIN. Cho phép truy cập Local Network/Firewall nếu macOS yêu cầu (chỉ mạng tin cậy). Nếu Mac không có IPv4 nội bộ hoặc mạng khách tách các thiết bị, không kết nối được.
3. Trên iPhone mở Safari → Chia sẻ → Thêm vào màn hình chính. Android mở Chrome → thêm vào màn hình chính. Ghép đôi trước khi thêm. Có lưu token và liên kết ghép đôi chứa token; giữ kín URL/QR. Khi IP đổi hoặc token bị thu hồi, ghép đôi lại. Web Remote không phải APK Android riêng và không hỗ trợ bóng nổi/UDP dò máy của Windows trong bản này.
4. Chỉ dùng LAN tin cậy: HTTP chưa mã hóa, không mở port 8765 ra Internet, không dùng Wi-Fi công cộng hoặc chuyển tiếp cổng. Đổi PIN/QR trên Mac để thu hồi tất cả token cũ; hủy ghép đôi trên điện thoại chỉ xóa token cục bộ.
5. Tìm bài rồi sao chép link YouTube, quay lại Remote, dán và thêm hàng chờ; có thể nhập tên bài tùy ý. Không tự đổi bài đang phát khi thêm.
6. Nếu IP Mac đổi, tắt/bật lại Remote và quét QR mới. Với router cấu hình DHCP ổn định, giữ IP Mac cố định sẽ thuận tiện hơn.

## Kiểm thử bắt buộc trước khi bán/giao khách
- Cài dự phòng trên macOS 11.6.5, xác minh mở được ứng dụng, mã máy hiện đúng, kích hoạt bằng KEY đúng máy; thử cả Intel/ARM nếu có.
- Thử TV/HDMI, YouTube video cho phép nhúng, MP4 local, chuyển qua lại nguồn nhạc, fade/MC, các âm thanh FX và giọng nói. Preview Video/Ảnh nhẹ/Ẩn, thay kích thước, đóng/mở lại app; loa chính không được ngắt khi chỉ đổi chế độ preview.
- Web Remote: PIN sai/đúng, QR, ghép đôi lưu qua lần mở lại, gửi link, chống trùng, xóa/phát bài, tua/âm lượng và FX; thay đổi hàng chờ trên Mac giữa các thao tác; đổi PIN/QR và kiểm tra thiết bị cũ bị từ chối; tắt/mở Remote; đổi Wi-Fi; chạy 10–20 phút khi trình chiếu.
- Máy khách không dùng chung Wi-Fi, YouTube cũ không tương thích WebKit hoặc giới hạn nhúng có thể ảnh hưởng. Bản PKG chưa ký Developer ID/notarize như bản gốc; chỉ mở khi biết nguồn gốc, không tắt Gatekeeper toàn hệ thống.

## Trạng thái và giới hạn
Mã Swift, HTML, icon và cấu hình build đã được chỉnh. Đã kiểm tra cú pháp JavaScript, ID HTML, tình huống UI/API mô phỏng bằng Node, Bash, YAML, plist, tài nguyên và tính toàn vẹn ZIP. Chưa biên dịch/chạy AppKit, Network.framework hoặc kiểm thử macOS/iPhone thật trong môi trường Linux hiện tại. Workflow sẽ kiểm tra parser Swift, biên dịch hai kiến trúc, tự kiểm tra mã ghép đôi và mô hình ổn định trước khi đóng gói; không thay thế kiểm thử thực tế.

V3.3 tiếp tục ưu tiên bố cục và thao tác giống Windows. Chưa chuyển đầy đủ các chức năng Windows 10.20.x như DJ Dual Deck/crossfade đồng thời, waveform, EQ/DSP, SmartShare APK/bóng nổi/liên kết chia sẻ native, và đăng nhập YouTube thống nhất. Không tuyên bố build thành công khi chưa chạy workflow trên macOS. Phiên bản Windows không bị sửa.

## Kiểm tra thêm V3.1
- Kéo cửa sổ và thanh phân chia; kiểm tra 16 nút, 2 cột danh sách, 10 ô và ẩn/hiện preview.
- Gán MP3 vào ô hiệu ứng, gán file/link vào ô nhanh, thoát/mở lại, kiểm tra khóa cấu hình, thử xóa hoặc đổi tên.
- Phát file/YouTube, đánh dấu mốc và nhảy đến; thử chuyển mượt và điều chỉnh âm lượng trong lúc chuyển.


## Kiểm thử V3.2
- Mở GIAO DIỆN, bỏ tích từng nút, ẩn cả FX, hàng chờ và ô nhanh. Mở lại, kiểm tra các nút trở về đúng vị trí, sau đó khóa cấu hình, đóng/mở app và mở khóa. Kiểm tra ở kích thước cửa sổ nhỏ. Việc ẩn giao diện không được làm gián đoạn nhạc.
- Trên máy Mac thật: bấm QR, kiểm tra ảnh xuất hiện khi báo Remote đang mở, quét bằng hai loại điện thoại, thử đổi PIN/QR và đổi IP. Nếu hiện lỗi mạng, kiểm tra cùng Wi-Fi, quyền Local Network và cổng 8765.
- Trên điện thoại: cả ba slider khóa mặc định; chạm/kéo trong lúc khóa không gửi lệnh. Mở riêng từng slider, kéo để thay đổi, khóa lại; giá trị thay đổi bên Mac vẫn hiển thị. Mở/khóa cả ba; làm mới trang kiểm tra lưu trạng thái. Tua khi bài đổi phải bị hủy hoặc bị server từ chối.
- Đã chạy kiểm thử JavaScript mô phỏng PIN, queue, khóa độc lập, khóa đồng loạt, chặn lệnh, cập nhật số liệu khi khóa, thao tác tua lỗi thời, lưu khóa qua reload. Đã kiểm tra tĩnh cấu hình đóng gói; workflow kiểm tra Swift/QR/mô hình layout trên macOS. Chưa chạy thực tế AppKit, QR scanner hay thiết bị iPhone/Android trong môi trường Linux.

## Kiểm thử V3.3 — trước sự kiện thật
1. Chọn bài từ hàng chờ, ngắt Internet trước khi phát: bài vẫn còn nếu chưa báo đang phát; thử lại hoặc phát file local. Thử YouTube không cho phép nhúng, file thiếu, đổi bài giữa lúc tải, hết bài có và không bật tự phát.
2. Khi chuyển YouTube ↔ MP4, kiểm tra tắt tiếng, âm lượng 40%, Fade Out/In và MC không tự nhảy về 100%. Trong lúc chuyển mượt, thử xóa bài kế tiếp và thử ngắt màn hình.
3. Rút HDMI khi đang phát, cắm lại và kiểm tra không tự phát, không tràn video lên màn điều khiển. Chọn màn khác, bấm Phát, kiểm tra ESC và chống ngủ. Kiểm tra đường tiếng thực tế trong Cài đặt âm thanh của macOS.
4. Thoát app hoặc kết thúc rồi mở lại: không phát nhạc tự động; xác nhận khôi phục, thử vị trí với YouTube/MP4. Xuất phiên, nhập lại sau khi tắt LED; kiểm tra hàng chờ/ô nhanh và không thay đổi KEY, mã ghép đôi.
5. Điện thoại: thử queue dài 65 bài, lên/xuống trang, đổi thứ tự trên máy rồi bấm lệnh cũ, phát ô nhanh, Fade/MC, lỗi và thử lại; khóa thanh âm lượng/thời gian/FX, thử mất kết nối. Các lệnh chuyển bài được xác nhận theo trình phát.
6. Đã chạy thành công test Node mô phỏng Remote và trình phát YouTube (cấp âm lượng/mute trước play, tag trạng thái/tiến độ, khóa, phân trang, lấy delta, lỗi và thao tác ô nhanh). Mô hình Swift có test cho UUID/migration, xác nhận mỗi lần phát, âm lượng và roundtrip phiên; chỉ chạy được trong workflow macOS. Chưa có kết quả native build hoặc test thiết bị thật.
