#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"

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
// 2. ĐỊNH NGHĨA 2 HÀM TỔNG BỌC CẤP CAO CHO AEAD
// ============================================================================


// ============================================================================
// 3. CHƯƠNG TRÌNH CHÍNH (TEST CHỨC NĂNG AEAD Y HỆT BẢN CŨ)
// ============================================================================
int main(void) {
    // --- SETUP GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- DỮ LIỆU TEST VECTOR (Gốc 10 Bytes) ---
    uint8_t key[16]   = {0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 
                         0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f};
    uint8_t nonce[16] = {0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 
                         0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f};
                         
    uint8_t ad[10]    = {0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa};
    uint8_t pt[10]    = {0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x00, 0x11, 0x22, 0x33};
    
    uint8_t ct[10];
    uint8_t tag[16];
    uint8_t decrypted_pt[10] = {0}; // Gán giá trị nền ban đầu bằng 0

        //Start signal
    debug_log(0x00, 0x1111111111111111); 

    // 2. Chạy mã hóa (Hàm này tự động gọi debug_log in CIPHER và TAG ra lần 1)
    ascon_all_aead_encrypt_packet(key, nonce, ad, 10, pt, 10, ct, tag); 

    debug_log(0xC0, bytes_to_u64(&ct[0], 8)); 
    debug_log(0xC1, bytes_to_u64(&ct[8], 2)); 

    // In Tag (16 bytes chia làm 2 gói 64-bit)
    debug_log(0xD1, bytes_to_u64(&tag[0], 8)); // 8 bytes cao (MSB)
    debug_log(0xD2, bytes_to_u64(&tag[8], 8)); // 8 bytes thấp (LSB)
    bool status = ascon_all_aead_decrypt_packet(key, nonce, ad, 10, ct, 10, decrypted_pt, tag);

    // 4. In kết quả xác thực (0x77) xem PASS hay FAIL
    debug_log(0x44, bytes_to_u64(&decrypted_pt[0], 8)); 
    debug_log(0x45, bytes_to_u64(&decrypted_pt[8], 2));
    debug_log(0x77, (uint64_t)status); 

    // 5. Phát lệnh kết thúc để Testbench tự ngắt mô phỏng
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    while(1);
    return 0;
}