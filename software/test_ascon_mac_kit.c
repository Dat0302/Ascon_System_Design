#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "libsteel.h"

// ============================================================================
// 1. CÁC HÀM PHỤ TRỢ (GPIO, DEBUG LOG, UART)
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

void uart_write_hex_byte(uint8_t byte) {
    uint8_t high_nibble = byte >> 4;
    uint8_t low_nibble = byte & 0x0F;
    
    // Gửi trực tiếp nửa byte cao
    if (high_nibble < 10) uart_write(RVSTEEL_UART, '0' + high_nibble);
    else                  uart_write(RVSTEEL_UART, 'A' + (high_nibble - 10));
    
    // Gửi trực tiếp nửa byte thấp
    if (low_nibble < 10)  uart_write(RVSTEEL_UART, '0' + low_nibble);
    else                  uart_write(RVSTEEL_UART, 'A' + (low_nibble - 10));
}

// ============================================================================
// 2. CHƯƠNG TRÌNH CHÍNH
// ============================================================================
int main(void) {
    // --- 1. SETUP NGOẠI VI GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0xFFFFFFFF); // Cấu hình 32-bit cho 8 LED
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. KHAI BÁO DỮ LIỆU ---
    uint8_t key[16] = {
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 
        0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F
    };
    
    uint8_t message[30] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E
    };
    
    uint8_t tag_out[16] = {0}; // MAC Tag luôn cố định 16 bytes (128-bit)

    // --- 3. CHẠY THUẬT TOÁN ASCON MAC ---
    debug_log(0x00, 0x5555555555555555); // Bắn cờ Start cho Waveform
    
    // Gọi hàm bọc Packet từ thư viện ascon.h
    ascon_all_mac_packet(key, message, sizeof(message), tag_out);

    // Bắn log ra Waveform (16 bytes = 2 cụm D1, D2)
    for (int i = 0; i < 2; i++) {
        uint64_t chunk = 0;
        for (int j = 0; j < 8; j++) {
            chunk |= ((uint64_t)tag_out[i * 8 + j]) << (56 - j * 8);
        }
        debug_log(0xD1 + i, chunk); 
    }
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    // --- 4. HIỂN THỊ LÊN 8 LED 7 ĐOẠN ---
    // Lấy 4 bytes đầu tiên của Tag (tương đương 8 ký tự Hex) để đẩy ra LED
    uint32_t led_data = ((uint32_t)tag_out[0] << 24) | 
                        ((uint32_t)tag_out[1] << 16) | 
                        ((uint32_t)tag_out[2] << 8)  | 
                         (uint32_t)tag_out[3];
    gpio_write_group(RVSTEEL_GPIO, led_data);

    // --- 5. XUẤT KẾT QUẢ QUA UART ---
    uart_set_baud_rate(RVSTEEL_UART, 9600, 50000000); 

    uart_write_string(RVSTEEL_UART, "\r\n================================\r\n");
    uart_write_string(RVSTEEL_UART, "    ASCON MAC HARDWARE RESULT   \r\n");
    uart_write_string(RVSTEEL_UART, "================================\r\n");
    
    // Gửi Key
    uart_write_string(RVSTEEL_UART, "KEY: 0x");
    for (int i = 0; i < 16; i++) {
        uart_write_hex_byte(key[i]);
    }
    
    // Gửi Tag
    uart_write_string(RVSTEEL_UART, "\r\nTAG: 0x");
    for (int i = 0; i < 16; i++) {
        uart_write_hex_byte(tag_out[i]);
    }
    uart_write_string(RVSTEEL_UART, "\r\n\r\n");

    while(1);
    return 0;
}