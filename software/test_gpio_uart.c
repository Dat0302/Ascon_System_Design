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
// 2. HELPER CHUYỂN ĐỔI HEX SANG UART
// ============================================================================
void uart_print_hex_byte(uint8_t byte) {
    uint8_t high_nibble = byte >> 4;
    uint8_t low_nibble = byte & 0x0F;
    
    if (high_nibble < 10) uart_write(RVSTEEL_UART, '0' + high_nibble);
    else                  uart_write(RVSTEEL_UART, 'A' + (high_nibble - 10));
    
    if (low_nibble < 10)  uart_write(RVSTEEL_UART, '0' + low_nibble);
    else                  uart_write(RVSTEEL_UART, 'A' + (low_nibble - 10));
}

// ============================================================================
// 3. CHƯƠNG TRÌNH CHÍNH
// ============================================================================
int main(void) {
    // --- 0. KHỞI TẠO TỐC ĐỘ BAUD CHO UART ---
    // Sử dụng đúng chuẩn RVSTEEL_UART như trong de2_kit.c của ông
    uart_set_baud_rate(RVSTEEL_UART, 9600, 50000000);

    // --- 1. SETUP NGOẠI VI GPIO ---
    gpio_set_output_group(RVSTEEL_GPIO, 0x800000FF);
    gpio_write_group(RVSTEEL_GPIO, 0);

    // --- 2. DỮ LIỆU TEST VECTOR ---
    uint8_t message[30] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E
    };
    uint8_t hash_out[32] = {0}; 

    debug_log(0x00, 0x5555555555555555); 
    ascon_all_hash_packet(message, sizeof(message), hash_out);

    // Xuất kết quả ra GPIO (Cho log Testbench)
    for (int i = 0; i < 4; i++) {
        uint64_t chunk = 0;
        for (int j = 0; j < 8; j++) {
            chunk |= ((uint64_t)hash_out[i * 8 + j]) << (56 - j * 8);
        }
        debug_log(0xD1 + i, chunk); 
    }

    // --- 3. XUẤT KẾT QUẢ RA UART ---
    uart_write_string(RVSTEEL_UART, "DIGEST: 0x");
    for (int i = 0; i < 32; i++) {
        uart_print_hex_byte(hash_out[i]);
    }
    uart_write_string(RVSTEEL_UART, "\r\n\r\n");

    // Lệnh báo kết thúc
    debug_log(0xFF, 0xEEEEEEEEEEEEEEEE); 

    while(1);
    return 0;
}