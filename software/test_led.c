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
    uart_write_string(RVSTEEL_UART, str);
}

// ============================================================================
// 2. CHƯƠNG TRÌNH CHÍNH
// ============================================================================
int main(void) {
    // --- 1. SETUP NGOẠI VI GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST VECTOR HASH ---
    uint8_t message[30] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E
    };
    uint8_t hash_out[32] = {0}; 

    // Mốc 0x00: Báo cho Testbench biết hệ thống bắt đầu chạy
    debug_log(0x00, 0x5555555555555555);

    // GỌI HÀM TỔNG HASH
    ascon_all_hash_packet(message, sizeof(message), hash_out);

    // --- 3. BỐC DỮ LIỆU HASH TỪ RAM IN RA TESTBENCH ---
    for (int i = 0; i < 4; i++) {
        uint64_t chunk = 0;
        for (int j = 0; j < 8; j++) {
            chunk |= ((uint64_t)hash_out[i * 8 + j]) << (56 - j * 8);
        }
        debug_log(0xE1 + i, chunk); 
    }
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    // --- 4. HIỂN THỊ LÊN LED 7 ĐOẠN ---
    // Lấy 4 byte đầu tiên của Hash để hiển thị (tương đương 8 LED 7 đoạn)
    uint32_t led_data = ((uint32_t)hash_out[0] << 24) | 
                        ((uint32_t)hash_out[1] << 16) | 
                        ((uint32_t)hash_out[2] << 8)  | 
                         (uint32_t)hash_out[3];
    gpio_set_output_group(RVSTEEL_GPIO, 0xFFFFFFFF);
    gpio_write_group(RVSTEEL_GPIO, led_data);

    // --- 5. GỬI KẾT QUẢ QUA UART ---
    // Cấu hình UART: Tốc độ 9600 baud, Xung nhịp hệ thống 50MHz (Khớp với DE2)
    uart_set_baud_rate(RVSTEEL_UART, 9600, 50000000); 

    uart_write_string(RVSTEEL_UART, "\r\n================================\r\n");
    uart_write_string(RVSTEEL_UART, "   ASCON HASH HARDWARE RESULT   \r\n");
    uart_write_string(RVSTEEL_UART, "================================\r\n");
    uart_write_string(RVSTEEL_UART, "DIGEST: 0x");

    // Vòng lặp gửi toàn bộ 32 bytes (256 bits)
    for (int i = 0; i < 32; i++) {
        uart_write_hex_byte(hash_out[i]);
    }
    
    uart_write_string(RVSTEEL_UART, "\r\n");

    while(1);
    return 0;
}