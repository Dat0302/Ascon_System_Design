#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"
// ============================================================================
// 1. CẤU HÌNH GPIO DEBUG GỐC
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
// 2. CHƯƠNG TRÌNH CHÍNH (TEST CHỨC NĂNG PRF)
// ============================================================================
int main(void) {
    // --- 1. SETUP NGOẠI VI GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST VECTOR (PRF chỉ dùng Key và Message) ---
    uint8_t key[16] = {0x0F, 0x0E, 0x0D, 0x0C, 0x0B, 0x0A, 0x09, 0x08, 
                       0x07, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01, 0x00};
                       
    uint8_t message[30] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E
    };
    
    // Cấu hình PRF vắt ra 16 bytes (128-bit)
    uint32_t my_t_length = 16; 
    uint8_t prf_out[32]; 

    // ========================================================================
    // BẮT ĐẦU CHẠY THUẬT TOÁN BẰNG HÀM TỔNG
    // ========================================================================
    
    debug_log(0x00, 0x4444444444444444); 

    ascon_all_prf_packet(key, message, sizeof(message), my_t_length, prf_out);


    uint64_t prf_hi = ((uint64_t)prf_out[0] << 56) | ((uint64_t)prf_out[1] << 48) |
                      ((uint64_t)prf_out[2] << 40) | ((uint64_t)prf_out[3] << 32) |
                      ((uint64_t)prf_out[4] << 24) | ((uint64_t)prf_out[5] << 16) |
                      ((uint64_t)prf_out[6] << 8)  | (uint64_t)prf_out[7];

    uint64_t prf_lo = ((uint64_t)prf_out[8] << 56) | ((uint64_t)prf_out[9] << 48) |
                      ((uint64_t)prf_out[10] << 40) | ((uint64_t)prf_out[11] << 32) |
                      ((uint64_t)prf_out[12] << 24) | ((uint64_t)prf_out[13] << 16) |
                      ((uint64_t)prf_out[14] << 8)  | (uint64_t)prf_out[15];

    debug_log(0xD1, prf_hi); 
    debug_log(0xD2, prf_lo); 

    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    while(1);
    return 0;
}