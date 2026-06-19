#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"
// ============================================================================
// 1. CẤU HÌNH GPIO DEBUG (Giữ nguyên gốc 100% của Đạt)
// ============================================================================
void gpio_send_byte(uint8_t data) {
    uint32_t val = (uint32_t)data;
    gpio_write_group(RVSTEEL_GPIO, val);
    gpio_write_group(RVSTEEL_GPIO, val | 0x80000000U);
    gpio_write_group(RVSTEEL_GPIO, val);
}

void debug_log(uint8_t id, uint64_t data) {
    gpio_send_byte(id); 
    for (int i = 0; i < 8; i++) {
        gpio_send_byte((uint8_t)(data >> (56 - 8 * i)));
    }
    gpio_send_byte(0xEE); 
}

// ============================================================================
// 2. CHƯƠNG TRÌNH CHÍNH (CHỈ TEST AEAD)
// ============================================================================
int main(void) {
    // --- 1. SETUP GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST (Mẫu) ---
    uint8_t key[16]   = {0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15};
    uint8_t nonce[16] = {0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15};
    uint8_t ad[10]    = {0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA};
    uint8_t pt[10]    = {0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x00,0x11,0x22,0x33};
    uint8_t ct[10];   
    uint8_t tag[16];
    
    // Thêm biến phục vụ cho công tác kiểm tra giải mã (Decrypt) sau này nếu cần
    uint8_t decrypted_pt[10];
    bool tag_verified = false;

    // --- 3. TIẾN TRÌNH TEST MÃ HÓA (ENCRYPT) ---
    
    // MARKER: Bắt đầu toàn bộ chương trình (ID: 0x00)
    debug_log(0x00, 0x1111111111111111); 

    // A. Khởi tạo Hardware (Cập nhật theo hàm mới: thêm ASCON_MODE_AEAD và t_length = 0)
    ascon_hw_init(ASCON_MODE_AEAD, key, nonce, 0);
    debug_log(0x01, 0x00000000AAAAAAAA); // Marker: Xong giai đoạn Init Pa

    // B. Xử lý Associated Data (Cập nhật theo hàm mới: thêm cờ ad_empty = false)
    // Driver sẽ tự động in log dữ liệu AD nạp vào với ID: 0xA0, 0xA1...
    ascon_hw_aead_process_ad(ad, sizeof(ad), false);
    debug_log(0x0F, 0xFFFFFFFFFFFFFFFF); // Marker ngăn cách giữa AD và Plaintext

    // C. Tiến hành Mã hóa 
    // Driver sẽ tự in log dữ liệu Plaintext nạp vào (ID: 0xB0...) 
    // và Ciphertext thu được (ID: 0xC0...), cuối cùng là chuỗi Tag (ID: 0xD1, 0xD2)
    ascon_hw_aead_encrypt(pt, sizeof(pt), ct, tag);
    debug_log(0x0E, 0x00000000CCCCCCCC); // Marker: Hoàn thành xong chu trình mã hóa AEAD

    // --- 4. TIẾN TRÌNH TEST GIẢI MÃ (DECRYPT) ĐỂ VERIFY ---
    // Khởi tạo lại phần cứng cho phiên giải mã mới
    ascon_hw_init(ASCON_MODE_AEAD, key, nonce, 0);
    
    // Xử lý lại Associated Data cho luồng nhận
    ascon_hw_aead_process_ad(ad, sizeof(ad), false);
    
    // Tiến hành giải mã Ciphertext (ct) thu được ở trên và đối chiếu với Tag gốc
    ascon_hw_aead_decrypt(ct, sizeof(ct), decrypted_pt, tag, &tag_verified);
    
    // In kết quả kiểm tra Tag ra GPIO Debug
    // Nếu tag_verified = true (1) -> Giải mã thành công, dữ liệu toàn vẹn
    debug_log(0x77, (uint64_t)tag_verified); 

    // MARKER: Kết thúc toàn bộ chương trình (ID: 0xFF)
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    while(1);
    return 0;
}