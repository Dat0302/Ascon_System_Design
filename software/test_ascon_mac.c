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
// 2. CHƯƠNG TRÌNH CHÍNH (TEST CHỨC NĂNG MAC)
// ============================================================================
int main(void) {
    // --- 1. SETUP GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST PHÙ HỢP CHẾ ĐỘ MAC (Khóa 128-bit + Thông điệp) ---
    uint8_t key[16] = {0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 
                       0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f};
                       
    // Tạo một thông điệp mẫu dài 45 bytes (Vượt quá 1 khung hình 32 bytes của phần cứng)
    // Khối 1 (32 bytes đầu): Đầy đủ từ 0xAA đến 32 bytes kế tiếp
    // Khối 2 (13 bytes cuối): Sẽ được Driver tự động chèn thêm đệm 0x80 và lấp đầy bằng số 0
    uint8_t message[45] = {
        0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x01, 0x02,
        0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A,
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
        0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x00,
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD
    };
    
    uint8_t mac_tag[16]; // Mảng hứng chuỗi định danh mã MAC trả về (128-bit)

    // --- 3. TIẾN TRÌNH TEST MAC ---
    
    // MARKER: Bắt đầu toàn bộ chương trình kiểm thử MAC (ID: 0x00)
    debug_log(0x00, 0x2222222222222222); 

    // A. Khởi tạo Hardware cho chế độ MAC
    ascon_all_mac_packet(key, message, sizeof(message), mac_tag);

    uint64_t mac_hi = ((uint64_t)mac_tag[0] << 56) | ((uint64_t)mac_tag[1] << 48) |
                      ((uint64_t)mac_tag[2] << 40) | ((uint64_t)mac_tag[3] << 32) |
                      ((uint64_t)mac_tag[4] << 24) | ((uint64_t)mac_tag[5] << 16) |
                      ((uint64_t)mac_tag[6] << 8)  | (uint64_t)mac_tag[7];
 

    uint64_t mac_lo = ((uint64_t)mac_tag[8] << 56) | ((uint64_t)mac_tag[9] << 48) |
                      ((uint64_t)mac_tag[10] << 40) | ((uint64_t)mac_tag[11] << 32) |
                      ((uint64_t)mac_tag[12] << 24) | ((uint64_t)mac_tag[13] << 16) |
                      ((uint64_t)mac_tag[14] << 8)  | (uint64_t)mac_tag[15];

    // Xuất chuỗi MAC Tag ra cổng debug của Testbench
    debug_log(0xD1, mac_hi); // In nửa cao của MAC Tag (Nhãn d1)
    debug_log(0xD2, mac_lo); // In nửa thấp của MAC Tag (Nhãn d2)
    // ========================================================================

    // MARKER: Kết thúc chu trình kiểm thử MAC (ID: 0xFF)
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE);

    while(1);
    return 0;
}