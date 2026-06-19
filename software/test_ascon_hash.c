#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"

// ============================================================================
// 1. CẤU HÌNH GPIO DEBUG GỐC (Dùng để in ra Testbench)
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
// 2. CHƯƠNG TRÌNH CHÍNH (TEST CHỨC NĂNG HASH)
// ============================================================================
int main(void) {
    // --- 1. SETUP NGOẠI VI GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST VECTOR (HASH CHỈ CẦN THÔNG ĐIỆP) ---
    // Thông điệp mẫu dài 30 bytes (hoặc bạn có thể dùng mảng rỗng len=0 để test)
    uint8_t message[30] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E
    };
    
    // Mảng hứng mã băm (Digest) chuẩn 256-bit (32 bytes) của ASCON-HASH
    uint8_t hash_out[32] = {0}; 

    // ========================================================================
    // BẮT ĐẦU CHẠY THUẬT TOÁN HASH
    // ========================================================================
    
    debug_log(0x00, 0x5555555555555555); 
    ascon_all_hash_packet(message, sizeof(message), hash_out);


    for (int i = 0; i < 4; i++) {
        uint64_t chunk = 0;
        for (int j = 0; j < 8; j++) {
            chunk |= ((uint64_t)hash_out[i * 8 + j]) << (56 - j * 8);
        }
        // Gọi debug_log với các mã ID: 0xE1, 0xE2, 0xE3, 0xE4 (Dành cho HASH)
        debug_log(0xE1 + i, chunk); 
    }

    // Mốc 0xFF: Kích hoạt ngắt mô phỏng tự động để kết thúc Testbench
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    while(1);
    return 0;
}