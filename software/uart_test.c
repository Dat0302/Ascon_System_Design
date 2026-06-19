#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"
// ============================================================================
// 1. CẤU HÌNH GPIO VÀ UART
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
// Hàm phụ trợ: Chuyển 1 byte thành 2 ký tự Hex và gửi qua UART
void uart_write_hex_byte(uint8_t byte) {
    const char hex_chars[] = "0123456789ABCDEF";
    char str[3];
    str[0] = hex_chars[byte >> 4];   // Lấy 4 bit cao
    str[1] = hex_chars[byte & 0x0F]; // Lấy 4 bit thấp
    str[2] = '\0';                   // Ký tự kết thúc chuỗi
    uart_write_string(DEFAULT_UART, str);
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
    
    // Mốc 0x00: Báo cho Testbench biết hệ thống bắt đầu chạy HASH
    debug_log(0x00, 0x5555555555555555); // Dùng mã 5555... để phân biệt với PRF

    // GỌI HÀM TỔNG HASH: Cực kỳ đơn giản, chỉ cần truyền Message và mảng hứng
    ascon_all_hash_packet(message, sizeof(message), hash_out);

    // ========================================================================
    // BỐC DỮ LIỆU HASH TỪ RAM IN RA TESTBENCH (256 BITS = 32 BYTES)
    // ========================================================================
    
    // Vòng lặp chia 32 bytes thành 4 khối 64-bit để in ra màn hình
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
    // 1. Cấu hình UART: Tốc độ 9600 baud, Xung nhịp hệ thống 50MHz
    uart_set_baud_rate(DEFAULT_UART, 9600, 50000000); 

    // 2. Gửi tiêu đề
    uart_write_string(DEFAULT_UART, "\r\n================================\r\n");
    uart_write_string(DEFAULT_UART, "   ASCON PRF HARDWARE RESULT    \r\n");
    uart_write_string(DEFAULT_UART, "================================\r\n");
    uart_write_string(DEFAULT_UART, "DIGEST: 0x");

    // 3. Vòng lặp gửi 32 bytes (256 bits)
    for (int i = 0; i < 32; i++) {
        uart_write_hex_byte(hash_out[i]);
    }
    
    // Xuống dòng sau khi in xong
    uart_write_string(DEFAULT_UART, "\r\n");
    while(1);
    return 0;
}